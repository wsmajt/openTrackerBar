import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Common
import qs.DCommon.Widgets as DCommonWidgets
import qs.Widgets

Item {
    id: root

    property bool active: false
    property real availableHeight: 420
    property var report: null
    property bool loading: false
    property bool recording: false
    property bool partialRecord: false
    property bool attempted: false
    property bool processStarted: false
    property bool timedOut: false
    property bool awaitingExit: false
    property string status: ""
    property string outputBuffer: ""
    property string errorBuffer: ""
    property int maxOutputChars: 262144
    property int maxErrorChars: 4096
    property int timeoutMs: 30000

    function normalize(data) {
        if (!data || typeof data !== "object" || Array.isArray(data) || data.schemaVersion !== 1 || !Array.isArray(data.observations))
            throw new Error("Invalid history document");

        var cutoff = Date.now() - 14 * 24 * 60 * 60 * 1000;
        var rows = [];
        data.observations.forEach(function(entry) {
            if (!entry || typeof entry !== "object" || Array.isArray(entry) || typeof entry.provider !== "string" || !entry.provider || typeof entry.observedAt !== "string")
                return;
            var time = Date.parse(entry.observedAt);
            if (!Number.isFinite(time) || time < cutoff || time > Date.now())
                return;
            var row = { provider: entry.provider, sourceId: typeof entry.sourceId === "string" ? entry.sourceId : "", observedAt: entry.observedAt, time: time, windows: [], amounts: [] };
            if (Array.isArray(entry.windows)) {
                entry.windows.forEach(function(w) {
                    if (w && typeof w.key === "string" && w.key && typeof w.usedPercent === "number" && Number.isFinite(w.usedPercent))
                        row.windows.push({ key: w.key, usedPercent: w.usedPercent });
                });
            }
            if (Array.isArray(entry.amounts)) {
                entry.amounts.forEach(function(a) {
                    if (a && typeof a.kind === "string" && typeof a.currency === "string" && a.currency && typeof a.value === "string" && /^-?\d+(?:\.\d+)?$/.test(a.value))
                        row.amounts.push({ kind: a.kind, currency: a.currency, value: a.value, period: typeof a.period === "string" ? a.period : "" });
                });
            }
            rows.push(row);
        });
        rows.sort(function(a, b) { return a.time - b.time; });
        return rows;
    }

    function sourceGroups(rows) {
        var groups = [];
        rows.forEach(function(row) {
            var group = groups.find(function(g) { return g.provider === row.provider && g.sourceId === row.sourceId; });
            if (!group) {
                group = { provider: row.provider, sourceId: row.sourceId, rows: [] };
                groups.push(group);
            }
            group.rows.push(row);
        });
        groups.sort(function(a, b) {
            if (a.provider !== b.provider) return a.provider < b.provider ? -1 : 1;
            var at = a.rows[0].time, bt = b.rows[0].time;
            return at - bt;
        });
        groups.forEach(function(group, index) { group.label = group.provider + " · source " + (index + 1); });
        return groups;
    }

    function comparisons(group) {
        var rows = group.rows;
        var latest = rows[rows.length - 1];
        var previous = rows.length > 1 ? rows[rows.length - 2] : null;
        var result = [];
        latest.windows.forEach(function(w) {
            var old = previous ? previous.windows.find(function(x) { return x.key === w.key; }) : null;
            result.push({ label: w.key, kind: "window", current: w.usedPercent + "%", previous: old ? old.usedPercent + "%" : "No earlier reading" });
        });
        latest.amounts.forEach(function(a) {
            var old = previous ? previous.amounts.find(function(x) { return x.kind === a.kind && x.currency === a.currency && x.period === a.period; }) : null;
            result.push({ label: a.kind + (a.period ? " · " + a.period : "") + " · " + a.currency, kind: "amount", current: a.value + " " + a.currency, previous: old ? old.value + " " + a.currency : "No earlier reading" });
        });
        return result;
    }

    function recordingWasPartial(exitCode, document) {
        return !!document && Array.isArray(document.observations) && document.observations.length > 0 && (exitCode !== 0 || !Array.isArray(document.errors) || document.errors.length > 0);
    }

    function recordNow() {
        if (loading || recording || awaitingExit) return;
        recording = true;
        attempted = true;
        partialRecord = false;
        processStarted = false;
        timedOut = false;
        outputBuffer = "";
        errorBuffer = "";
        status = "Recording current usage…";
        recordProcess.running = true;
        if (recordProcess.running) watchdog.restart();
        else fail("OpenTracker CLI could not start. Install or update it, then try again.");
    }

    function refresh(clearPartial) {
        if (loading || awaitingExit) return;
        attempted = true;
        loading = true;
        recording = false;
        if (clearPartial !== false) partialRecord = false;
        report = null;
        timedOut = false;
        processStarted = false;
        outputBuffer = "";
        errorBuffer = "";
        status = "Loading history…";
        historyProcess.running = true;
        if (historyProcess.running) watchdog.restart();
        else fail("OpenTracker CLI could not start. Install or update it, then try again.");
    }

    function fail(message) {
        loading = false;
        recording = false;
        report = null;
        status = message;
        watchdog.stop();
    }

    function stopRequest(message) {
        timedOut = true;
        awaitingExit = true;
        loading = false;
        status = message;
        watchdog.stop();
        if (recording) recordProcess.signal(9);
        else historyProcess.signal(9);
    }

    function finishRecord(exitCode) {
        if (timedOut || awaitingExit) { timedOut = false; awaitingExit = false; recording = false; return; }
        watchdog.stop();
        recording = false;
        var document = null;
        try { document = JSON.parse(outputBuffer); } catch (error) {}
        if (!processStarted) {
            fail("OpenTracker CLI could not start. Install or update it, then try again.");
            return;
        }
        partialRecord = recordingWasPartial(exitCode, document);
        status = partialRecord ? "Some providers could not be recorded. Showing saved history where available." : exitCode !== 0 ? "No provider readings were recorded. Showing saved history." : "Loading saved history…";
        refresh(false);
    }

    function finish(exitCode) {
        if (timedOut || awaitingExit) { timedOut = false; awaitingExit = false; return; }
        watchdog.stop();
        loading = false;
        if (exitCode !== 0) {
            var output = String(errorBuffer || "").toLowerCase();
            if (!processStarted) fail("OpenTracker CLI could not start. Install or update it, then try again.");
            else if (/unknown command|unknown subcommand/.test(output)) fail("History needs a newer OpenTracker CLI. Update it, then retry.");
            else fail("Could not load history. Check your setup and try again.");
            return;
        }
        try {
            report = normalize(JSON.parse(outputBuffer));
            status = partialRecord ? "Some providers could not be recorded. Showing saved history where available." : "";
        } catch (error) {
            fail("OpenTracker returned invalid history data. Update it, then retry.");
        }
    }

    implicitHeight: Math.min(contentColumn.implicitHeight + Theme.spacingM * 2, Math.max(0, availableHeight))
    onActiveChanged: if (active && !attempted && !loading && !report) refresh()

    DCommonWidgets.DFlickable {
        anchors.fill: parent
        contentWidth: width
        contentHeight: contentColumn.implicitHeight + Theme.spacingM * 2
        clip: true
        showScrollBar: true
        fadeEdges: true

        Column {
            id: contentColumn
            x: Theme.spacingM
            y: Theme.spacingM
            width: parent.width - Theme.spacingM * 2
            spacing: Theme.spacingS

            Item {
                width: parent.width
                height: Math.max(refreshButton.implicitHeight, recordButton.implicitHeight)
                StyledText {
                    text: "History"
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    font.pixelSize: Theme.fontSizeMedium
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                }
                DCommonWidgets.DButton {
                    id: refreshButton
                    objectName: "historyRefresh"
                    anchors.right: recordButton.left
                    anchors.rightMargin: Theme.spacingS
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.loading ? "Loading…" : root.report ? "Refresh" : "Retry"
                    enabled: !root.loading && !root.recording && !root.awaitingExit
                    onClicked: root.refresh()
                }
                DCommonWidgets.DButton {
                    id: recordButton
                    objectName: "historyRecordNow"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: root.recording ? "Recording…" : "Record now"
                    enabled: !root.loading && !root.recording && !root.awaitingExit
                    onClicked: root.recordNow()
                }
            }

            StyledText {
                width: parent.width
                text: "Providers do not all confirm a unique account identity. Proxy rows are not recorded."
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }

            StyledText {
                objectName: "historyEmpty"
                visible: !!root.report && root.report.length === 0
                width: parent.width
                text: "No saved history yet. Select Record now to save current provider readings."
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }

            Repeater {
                model: root.report ? root.sourceGroups(root.report) : []
                delegate: Column {
                    required property var modelData
                    width: contentColumn.width
                    spacing: Theme.spacingXS
                    StyledText {
                        width: parent.width
                        text: modelData.label
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                    }
                    Repeater {
                        model: root.comparisons(modelData)
                        delegate: RowLayout {
                            required property var modelData
                            width: parent.width
                            spacing: Theme.spacingS
                            StyledText {
                                Layout.fillWidth: true
                                Layout.preferredWidth: parent.width * 0.38
                                text: modelData.label
                                wrapMode: Text.WordWrap
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                            }
                            StyledText {
                                Layout.fillWidth: true
                                text: modelData.current + "  ·  was " + modelData.previous
                                wrapMode: Text.WordWrap
                                font.pixelSize: Theme.fontSizeSmall
                                font.family: "monospace"
                                color: Theme.surfaceText
                            }
                        }
                    }
                    StyledText {
                        visible: root.comparisons(modelData).length === 0
                        width: parent.width
                        text: "No usage readings in this period."
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                    }
                }
            }

            StyledText {
                objectName: "historyStatus"
                visible: !!root.status
                width: parent.width
                text: root.status
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: root.loading ? Theme.surfaceVariantText : Theme.error
            }
        }
    }

    Process {
        id: historyProcess
        command: ["opentracker", "history"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => root.finish(exitCode)
        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest("History returned too much data to display. Try again later.");
                    return;
                }
                root.outputBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: (line) => root.errorBuffer = (root.errorBuffer + line + "\n").slice(-root.maxErrorChars)
        }
    }

    Process {
        id: recordProcess
        command: ["opentracker", "fetch", "all", "--format", "normalized", "--record-history"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => root.finishRecord(exitCode)
        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest("Recording returned too much data to display. Try again.");
                    return;
                }
                root.outputBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: (line) => root.errorBuffer = (root.errorBuffer + line + "\n").slice(-root.maxErrorChars)
        }
    }

    Timer {
        id: watchdog
        interval: root.timeoutMs
        repeat: false
        onTriggered: root.stopRequest("History lookup timed out. Try again.")
    }
}
