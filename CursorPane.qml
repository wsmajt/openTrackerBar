import QtQuick
import Quickshell.Io
import qs.Common
import qs.Widgets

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
    property bool attempted: false
    property bool timedOut: false
    property bool awaitingExit: false
    property int timeoutMs: 30000
    signal refreshRequested()

    function refresh() {
        if (loading || awaitingExit)
            return;
        attempted = true;
        loading = true;
        timedOut = false;
        status = "Loading Cursor usage…";
        outputBuffer = "";
        errorBuffer = "";
        processStarted = false;
        fetchProcess.running = true;
        if (fetchProcess.running)
            watchdog.restart();
        else
            fail("OpenTracker CLI could not start. Install or update it, then try again.");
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
        if (!processStarted) {
            fail("OpenTracker CLI could not start. Install or update it, then try again.");
            return;
        }
        if (exitCode !== 0) {
            fail(failureMessage(errorBuffer, processStarted));
            return;
        }
        try {
            var data = JSON.parse(outputBuffer);
            if (!Array.isArray(data))
                throw new Error("Expected a list");
            var item = data.find(function (entry) {
                return entry && typeof entry === "object" && !Array.isArray(entry) && entry.provider === "cursor";
            });
            usage = item ? safeUsage(item.usage) : null;
            status = "";
        } catch (error) {
            fail("OpenTracker returned invalid Cursor usage data. Update it, then try again.");
        }
    }

    function failureMessage(stderr, started) {
        if (!started)
            return "OpenTracker CLI could not start. Install or update it, then try again.";
        var failure = String(stderr || "");
        if (/unknown command|unknown subcommand|unknown provider/i.test(failure))
            return "Cursor usage needs a newer OpenTracker CLI. Update it, then try again.";
        if (/timed out|timeout|deadline exceeded/i.test(failure))
            return "Cursor usage request timed out. Check your connection, then try again.";
        if (/not configured|not logged in|no credentials|cursor-agent.{0,30}(?:auth|config|file)|(?:auth|session).{0,30}(?:expired|rejected|invalid)|(?:expired|rejected).{0,30}(?:session|sign.?in)/i.test(failure))
            return "Cursor is not signed in. Run cursor-agent login, then try again.";
        return "Could not load Cursor usage. Try again.";
    }

    function stopRequest(message) {
        timedOut = true;
        awaitingExit = true;
        loading = false;
        usage = null;
        status = message;
        watchdog.stop();
        fetchProcess.signal(9);
    }

    onActiveChanged: if (active && !attempted) refresh()
    onRefreshRequested: refresh()

    function safeUsage(value) {
        if (!value || typeof value !== "object" || Array.isArray(value) || value.experimental !== true)
            return null;
        var result = { experimental: true, windows: [] };
        if (typeof value.plan === "string" && value.plan.trim())
            result.plan = value.plan.trim();
        if (typeof value.spendUsd === "string" && /^\d+(?:\.\d+)?$/.test(value.spendUsd))
            result.spendUsd = value.spendUsd;
        if (Array.isArray(value.windows)) {
            value.windows.forEach(function (window) {
                if (!window || typeof window !== "object" || Array.isArray(window) || ["monthly", "plan"].indexOf(window.id) === -1 || typeof window.usedPercent !== "number" || !Number.isFinite(window.usedPercent))
                    return;
                var normalized = { id: window.id, usedPercent: window.usedPercent };
                if (typeof window.resetsAt === "string" && Number.isFinite(Date.parse(window.resetsAt)))
                    normalized.resetsAt = window.resetsAt;
                result.windows.push(normalized);
            });
        }
        return result;
    }

    function amountLabel(value) {
        return /^\d+(?:\.\d+)?$/.test(value) ? "$" + value : "";
    }

    readonly property var safe: root.safeUsage(root.usage)
    implicitHeight: Math.min(content.implicitHeight + Theme.spacingM * 2, Math.max(0, availableHeight))

    Rectangle {
        anchors.fill: parent
        radius: Theme.cornerRadius
        color: Theme.surfaceContainerHigh
    }

    Column {
        id: content
        x: Theme.spacingM
        y: Theme.spacingM
        width: parent.width - Theme.spacingM * 2
        spacing: Theme.spacingS

        Row {
            id: header
            width: parent.width
            height: Math.max(title.implicitHeight, refreshButton.height)
            spacing: Theme.spacingS
            Item {
                width: parent.width - refreshButton.width - Theme.spacingS
                height: parent.height
                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingS
            Loader {
                objectName: "providerHeaderLogo"
                sourceComponent: root.providerMarkComponent
                width: sourceComponent ? Theme.iconSizeSmall : 0
                height: Theme.iconSizeSmall
                anchors.verticalCenter: parent.verticalCenter
            }
    StyledText {
                id: title
                text: "Cursor"
                font.pixelSize: Theme.fontSizeMedium
                font.weight: Font.Medium
                color: Theme.surfaceText
                anchors.verticalCenter: parent.verticalCenter
            }
                }
            }
            DankActionButton {
                id: refreshButton
                objectName: "cursorRefresh"
                iconName: root.loading ? "progress_activity" : "refresh"
                iconSize: Theme.iconSizeSmall
                buttonSize: Theme.buttonHeightXS
                iconColor: Theme.surfaceText
                backgroundColor: "transparent"
                tooltipText: root.loading ? "Refreshing Cursor usage" : "Refresh Cursor usage"
                Accessible.name: tooltipText
                enabled: !root.loading
                anchors.verticalCenter: parent.verticalCenter
                onClicked: root.refreshRequested()
            }
        }

        StyledText {
            width: parent.width
            text: "Experimental. Usage may be unavailable or incomplete."
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }

        StyledText {
            visible: !!root.safe && !!root.safe.plan
            width: parent.width
            text: root.safe && root.safe.plan ? root.safe.plan : ""
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceText
        }

        Repeater {
            model: root.safe ? root.safe.windows : []
            delegate: Column {
                required property var modelData
                width: content.width
                spacing: 2
                StyledText {
                    width: parent.width
                    text: modelData.id === "monthly" ? "Monthly" : "Plan"
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }
                StyledText {
                    width: parent.width
                    text: modelData.usedPercent + "% used"
                    font.pixelSize: Theme.fontSizeMedium
                    color: Theme.surfaceText
                }
                Rectangle {
                    width: parent.width
                    height: 5
                    radius: height / 2
                    color: Theme.surfaceContainerHighest
                    Rectangle {
                        width: parent.width * Math.max(0, Math.min(100, modelData.usedPercent)) / 100
                        height: parent.height
                        radius: parent.radius
                        color: modelData.usedPercent >= 80 ? Theme.error : modelData.usedPercent >= 60 ? Theme.warning : Theme.success
                    }
                }
                StyledText {
                    visible: !!modelData.resetsAt
                    width: parent.width
                    text: modelData.resetsAt ? "Resets " + Qt.formatDateTime(new Date(modelData.resetsAt), "d MMM yyyy") : ""
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }
            }
        }

        StyledText {
            visible: !!root.safe && !!root.safe.spendUsd
            width: parent.width
            text: root.safe && root.safe.spendUsd ? "Reported plan spend " + root.amountLabel(root.safe.spendUsd) : ""
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }

        StyledText {
            visible: !root.loading && !root.status && (!root.safe || (!root.safe.plan && !root.safe.windows.length && !root.safe.spendUsd))
            width: parent.width
            text: "Usage reported by Cursor is not available."
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }

        StyledText {
            visible: root.loading || !!root.status
            width: parent.width
            text: root.status || "Loading Cursor usage…"
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.fontSizeSmall
            color: root.loading ? Theme.surfaceVariantText : Theme.error
        }

        StyledText {
            objectName: "cursorLoginHint"
            visible: !root.safe
            width: parent.width
            text: "If usage is unavailable, sign in with cursor-agent login, then try again."
            wrapMode: Text.WordWrap
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }
    }

    Process {
        id: fetchProcess
        command: ["opentracker", "fetch", "cursor"]
        onStarted: root.processStarted = true
        onExited: exitCode => root.finish(exitCode)
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                if (root.outputBuffer.length + data.length > 65536) {
                    root.stopRequest("Cursor returned too much data to display. Update OpenTracker, then retry.");
                    return;
                }
                root.outputBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => root.errorBuffer = (root.errorBuffer + line + "\n").slice(-4096)
        }
    }

    Timer {
        id: watchdog
        interval: root.timeoutMs
        repeat: false
        onTriggered: {
            root.stopRequest("Cursor lookup timed out. Try again.");
        }
    }
}
