import QtQuick
import Quickshell.Io
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommonWidgets

Item {
    id: root
    property bool active: false
    property Component providerMarkComponent: null
    property real availableHeight: 420
    property var usage: null
    property string status: ""
    property bool loading: false
    property string outputBuffer: ""
    property string errorBuffer: ""
    property bool processStarted: false
    property bool timedOut: false
    property bool awaitingExit: false
    property int timeoutMs: 35000
    signal refreshRequested()

    function refresh() {
        if (loading || awaitingExit) return;
        loading = true;
        timedOut = false;
        status = "Loading Antigravity usage…";
        outputBuffer = "";
        errorBuffer = "";
        processStarted = false;
        fetchProcess.running = true;
        if (fetchProcess.running) watchdog.restart();
        else fail("OpenTracker CLI could not start. Install or update it, then try again.");
    }
    function fail(message) {
        loading = false;
        usage = null;
        status = message;
        watchdog.stop();
    }
    function finish(exitCode) {
        if (timedOut || awaitingExit) {
            timedOut = false;
            awaitingExit = false;
            return;
        }
        watchdog.stop();
        loading = false;
        if (!processStarted) { fail("OpenTracker CLI could not start. Install or update it, then try again."); return; }
        if (exitCode !== 0) { fail(failureMessage(errorBuffer, processStarted)); return; }
        try {
            var data = JSON.parse(outputBuffer);
            if (!Array.isArray(data)) throw new Error("Expected a list");
            var item = data.find(function (entry) { return entry && typeof entry === "object" && !Array.isArray(entry) && entry.provider === "antigravity"; });
            usage = item ? safeUsage(item.usage) : null;
            if (!usage) { fail("OpenTracker returned invalid Antigravity usage data. Update it, then try again."); return; }
            status = "";
        } catch (error) { fail("OpenTracker returned invalid Antigravity usage data. Update it, then try again."); }
    }
    function failureMessage(stderr, started) {
        if (!started || /failed to start|executable.*not found|exec format error|command not found/i.test(String(stderr || ""))) return "OpenTracker CLI could not start. Install or update it, then try again.";
        var failure = String(stderr || "");
        if (/unknown command|unknown subcommand|unknown provider|unsupported (?:provider|operation)|not supported/i.test(failure)) return "This OpenTracker version does not support Antigravity usage yet. Update it, then try again.";
        if (/antigravity.{0,50}(?:version|requires)|(?:version|requires).{0,50}agy|agy.{0,40}(?:version|upgrade|update)/i.test(failure)) return "Update Antigravity CLI (agy) to the required version, then try again.";
        if (/agy was not found|agy.{0,30}(?:not installed|missing)|(?:not installed|missing).{0,30}agy/i.test(failure)) return "Install Antigravity CLI (agy), then try again.";
        if (/unknown command|unknown subcommand|unknown provider/i.test(failure)) return "Antigravity usage needs a newer OpenTracker CLI. Update it, then try again.";
        if (/timed out|timeout|deadline exceeded/i.test(failure)) return "Antigravity usage request timed out. Check your connection, then try again.";
        if (/unsupported measurements?|no supported measurements?|usage measurements?.{0,30}(?:unavailable|unsupported)|measurements?.{0,30}(?:unavailable|unsupported)/i.test(failure)) return "Antigravity did not report supported usage measurements.";
        if (/not configured|not logged in|no credentials|antigravity.{0,30}(?:auth|config|file)|(?:auth|session).{0,30}(?:expired|rejected|invalid)|sign.?in|required|unauthorized/i.test(failure)) return "Antigravity is not set up for usage tracking. Check your Antigravity sign-in, then try again.";
        return "Could not load Antigravity usage. Try again.";
    }
    function stopRequest(message) {
        timedOut = true; awaitingExit = true; loading = false; usage = null; status = message;
        watchdog.stop(); fetchProcess.signal(15);
    }
    onRefreshRequested: refresh()

    function safeUsage(value) {
        if (!value || typeof value !== "object" || Array.isArray(value) || value.experimental !== true || !Array.isArray(value.groups)) return null;
        var result = { experimental: true, groups: [] };
        value.groups.forEach(function (group) {
            if (!group || typeof group !== "object" || Array.isArray(group) || typeof group.label !== "string" || !group.label.trim() || !Array.isArray(group.windows)) throw new Error("Invalid usage group");
            var normalized = { label: group.label.trim(), windows: [] };
            group.windows.forEach(function (window) {
                if (!window || typeof window !== "object" || Array.isArray(window) || ["5h", "weekly"].indexOf(window.id) === -1 || typeof window.usedPercent !== "number" || !Number.isFinite(window.usedPercent) || window.usedPercent < 0 || window.usedPercent > 100) return;
                var entry = { id: window.id, usedPercent: window.usedPercent };
                if (typeof window.resetsAt === "string" && Number.isFinite(Date.parse(window.resetsAt))) entry.resetsAt = window.resetsAt;
                normalized.windows.push(entry);
            });
            if (normalized.windows.length) result.groups.push(normalized);
        });
        return result;
    }
    readonly property var safe: safeUsage(usage)
    implicitHeight: Math.min(content.implicitHeight + Theme.spacingM * 2, Math.max(0, availableHeight))

    Rectangle { anchors.fill: parent; radius: Theme.cornerRadius; color: Theme.surfaceContainerHigh }
    DCommonWidgets.DFlickable {
        id: viewport
        anchors.fill: parent
        contentWidth: width
        contentHeight: content.implicitHeight + Theme.spacingM * 2
        clip: true
        showScrollBar: contentHeight > height
        fadeEdges: contentHeight > height
    Column {
        id: content
        x: Theme.spacingM; y: Theme.spacingM; width: viewport.width - Theme.spacingM * 2; spacing: Theme.spacingS
        Row {
            width: parent.width; height: Math.max(title.implicitHeight, refreshButton.height); spacing: Theme.spacingS
            Row {
                width: parent.width - refreshButton.width - Theme.spacingS; height: parent.height; spacing: Theme.spacingS
                Loader { sourceComponent: root.providerMarkComponent; width: Theme.iconSizeSmall; height: Theme.iconSizeSmall; anchors.verticalCenter: parent.verticalCenter }
                StyledText { id: title; text: "Antigravity"; font.pixelSize: Theme.fontSizeMedium; font.weight: Font.Medium; color: Theme.surfaceText; anchors.verticalCenter: parent.verticalCenter }
            }
            DankActionButton {
                id: refreshButton; objectName: "antigravityRefresh"
                iconName: root.loading ? "progress_activity" : "refresh"; iconSize: Theme.iconSizeSmall; buttonSize: Theme.buttonHeightXS
                iconColor: Theme.surfaceText; backgroundColor: "transparent"
                tooltipText: root.loading ? "Refreshing Antigravity usage" : "Refresh Antigravity usage"
                Accessible.name: tooltipText; enabled: !root.loading && !root.awaitingExit; anchors.verticalCenter: parent.verticalCenter
                onClicked: root.refreshRequested()
            }
        }
        StyledText { width: parent.width; text: "Experimental. Usage may be unavailable or incomplete."; wrapMode: Text.WordWrap; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
        Repeater {
            model: root.safe ? root.safe.groups : []
            delegate: Column {
                required property var modelData
                width: content.width; spacing: Theme.spacingXS
                StyledText { width: parent.width; text: modelData.label; font.pixelSize: Theme.fontSizeSmall; font.weight: Font.Medium; color: Theme.surfaceText }
                Repeater {
                    model: modelData.windows
                    delegate: Column {
                        required property var modelData
                        width: parent.width; spacing: 2
                        StyledText { width: parent.width; text: modelData.id === "5h" ? "5-hour" : "Weekly"; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                        StyledText { width: parent.width; text: modelData.usedPercent + "% used"; font.pixelSize: Theme.fontSizeMedium; color: Theme.surfaceText }
                        Rectangle {
                            width: parent.width; height: 5; radius: height / 2; color: Theme.surfaceContainerHighest
                            Rectangle { width: parent.width * Math.max(0, Math.min(100, modelData.usedPercent)) / 100; height: parent.height; radius: parent.radius; color: modelData.usedPercent >= 80 ? Theme.error : modelData.usedPercent >= 60 ? Theme.warning : Theme.success }
                        }
                        StyledText { visible: !!modelData.resetsAt; width: parent.width; text: modelData.resetsAt ? "Resets " + Qt.formatDateTime(new Date(modelData.resetsAt), "d MMM yyyy") : ""; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
                    }
                }
            }
        }
        StyledText { visible: !root.loading && !root.status && (!root.safe || !root.safe.groups.length); width: parent.width; text: "Select refresh to read usage."; wrapMode: Text.WordWrap; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
        StyledText { visible: root.loading || !!root.status; width: parent.width; text: root.status || "Loading Antigravity usage…"; wrapMode: Text.WordWrap; font.pixelSize: Theme.fontSizeSmall; color: root.loading ? Theme.surfaceVariantText : Theme.error }
        StyledText { objectName: "antigravitySetupHint"; visible: !root.safe && !root.loading && !root.status; width: parent.width; text: "Check that Antigravity is signed in and OpenTracker is up to date."; wrapMode: Text.WordWrap; font.pixelSize: Theme.fontSizeSmall; color: Theme.surfaceVariantText }
    }
    }
    Process {
        id: fetchProcess; command: ["opentracker", "fetch", "antigravity"]
        onStarted: root.processStarted = true
        onExited: exitCode => root.finish(exitCode)
        stdout: SplitParser { splitMarker: ""; onRead: data => { if (root.outputBuffer.length + data.length > 65536) { root.stopRequest("Antigravity returned too much data to display. Update OpenTracker, then retry."); return; } root.outputBuffer += data; } }
        stderr: SplitParser { onRead: line => root.errorBuffer = (root.errorBuffer + line + "\n").slice(-4096) }
    }
    Timer { id: watchdog; interval: root.timeoutMs; repeat: false; onTriggered: root.stopRequest("Antigravity lookup timed out. Try again.") }
}
