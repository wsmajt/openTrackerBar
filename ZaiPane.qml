import QtQuick
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommonWidgets

Item {
    id: root

    property bool active: false
    property real availableHeight: 420
    property bool loading: false
    property var usage: null
    property string status: ""
    property string outputBuffer: ""
    property string errorBuffer: ""
    property bool processStarted: false
    property bool attempted: false
    property bool timedOut: false
    property bool awaitingExit: false
    property int maxOutputChars: 65536
    property int maxErrorChars: 4096
    property int timeoutMs: 30000

    implicitHeight: Math.min(contentColumn.implicitHeight + Theme.spacingM * 2, Math.max(0, availableHeight))

    onActiveChanged: {
        if (active && !attempted && !loading && !usage)
            refresh();
    }

    function normalize(data) {
        if (!Array.isArray(data))
            throw new Error("Expected a list");
        var item = data.find(function (entry) {
            return entry && typeof entry === "object" && !Array.isArray(entry) && entry.provider === "zai";
        });
        if (!item || !item.usage || typeof item.usage !== "object" || Array.isArray(item.usage))
            throw new Error("Missing usage");
        function windowValue(value) {
            if (!value || typeof value !== "object" || Array.isArray(value))
                return null;
            var percent = value.usedPercent;
            if ((typeof percent !== "number" && typeof percent !== "string") || String(percent).trim() === "" || !Number.isFinite(Number(percent)) || Number(percent) < 0 || Number(percent) > 100)
                return null;
            var result = {
                usedPercent: Number(percent)
            };
            if (typeof value.resetsAt === "string" && value.resetsAt.trim())
                result.resetsAt = value.resetsAt;
            if (typeof value.windowMinutes === "number" && Number.isFinite(value.windowMinutes) && value.windowMinutes > 0)
                result.windowMinutes = value.windowMinutes;
            return result;
        }
        var fiveHour = windowValue(item.usage.fiveHour);
        var weekly = windowValue(item.usage.weekly);
        if (!fiveHour && !weekly)
            throw new Error("Missing usage windows");
        return {
            plan: typeof item.usage.plan === "string" ? item.usage.plan : "",
            fiveHour: fiveHour,
            weekly: weekly
        };
    }

    function refresh() {
        if (loading || awaitingExit)
            return;
        attempted = true;
        loading = true;
        timedOut = false;
        processStarted = false;
        outputBuffer = "";
        errorBuffer = "";
        status = "Loading Z.ai usage…";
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

    function stopRequest(message) {
        timedOut = true;
        awaitingExit = true;
        loading = false;
        status = message;
        watchdog.stop();
        if (awaitingExit)
            fetchProcess.signal(9);
        else
            fetchProcess.running = false;
    }

    function finish(exitCode) {
        if (timedOut || awaitingExit) {
            timedOut = false;
            awaitingExit = false;
            return;
        }
        watchdog.stop();
        loading = false;
        if (exitCode !== 0) {
            var output = String(errorBuffer || "").toLowerCase();
            if (!processStarted)
                fail("OpenTracker CLI could not start. Install or update it, then try again.");
            else if (/unknown command|unknown subcommand|unknown provider/.test(output))
                fail("Z.ai needs a newer OpenTracker CLI. Update it, then retry.");
            else if (/not configured|not logged in|no credentials/.test(output))
                fail("Z.ai is not configured. Run opentracker login zai, then retry.");
            else
                fail("Could not load Z.ai usage. Check your API key and try again.");
            return;
        }
        try {
            usage = normalize(JSON.parse(outputBuffer));
            status = "";
        } catch (error) {
            fail("OpenTracker returned Z.ai data this view cannot read. Update it, then retry.");
        }
    }

    function windowLabel(value) {
        if (!value)
            return "";
        var label = Math.round(value.usedPercent) + "% used";
        if (value.resetsAt) {
            var time = Date.parse(value.resetsAt);
            if (Number.isFinite(time))
                label += " · resets " + Qt.formatDateTime(new Date(time), "d MMM, h:mm AP");
        }
        return label;
    }

    DCommonWidgets.DFlickable {
        id: flickable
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
            width: flickable.width - Theme.spacingM * 2
            spacing: Theme.spacingS

            Item {
                width: parent.width
                height: refreshButton.implicitHeight
                Row {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingS
                    StyledText {
                        text: "Z.ai"
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }
                    Rectangle {
                        radius: height / 2
                        width: experimentalLabel.implicitWidth + Theme.spacingS * 2
                        height: experimentalLabel.implicitHeight + 4
                        color: Theme.surfaceContainerHigh
                        anchors.verticalCenter: parent.verticalCenter
                        StyledText {
                            id: experimentalLabel
                            anchors.centerIn: parent
                            text: "Experimental"
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                        }
                    }
                }
                DCommonWidgets.DButton {
                    id: refreshButton
                    objectName: "zaiRefresh"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: loading ? "Loading…" : awaitingExit ? "Stopping…" : usage ? "Refresh" : "Retry"
                    enabled: !loading && !awaitingExit
                    onClicked: root.refresh()
                }
            }

            StyledText {
                objectName: "zaiPlan"
                visible: !!root.usage && !!root.usage.plan
                text: root.usage ? root.usage.plan : ""
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }

            Repeater {
                model: root.usage ? [
                    {
                        label: "5-hour",
                        value: root.usage.fiveHour
                    },
                    {
                        label: "Weekly",
                        value: root.usage.weekly
                    }
                ].filter(function (entry) {
                    return !!entry.value;
                }) : []
                delegate: Column {
                    required property var modelData
                    width: contentColumn.width
                    spacing: 4
                    Item {
                        width: parent.width
                        height: Math.max(windowName.implicitHeight, windowDetails.implicitHeight)
                        StyledText {
                            id: windowName
                            anchors.left: parent.left
                            text: modelData.label
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }
                        StyledText {
                            id: windowDetails
                            anchors.right: parent.right
                            text: root.windowLabel(modelData.value)
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                        }
                    }
                    Rectangle {
                        width: parent.width
                        height: 5
                        radius: height / 2
                        color: Theme.surfaceContainerHigh
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(100, modelData.value.usedPercent)) / 100
                            height: parent.height
                            radius: parent.radius
                            color: modelData.value.usedPercent >= 80 ? Theme.error : modelData.value.usedPercent >= 60 ? Theme.warning : Theme.success
                        }
                    }
                }
            }

            StyledText {
                objectName: "zaiStatus"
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
        id: fetchProcess
        command: ["opentracker", "fetch", "zai"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest("Z.ai returned too much data to display. Update OpenTracker, then retry.");
                    return;
                }
                root.outputBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => root.errorBuffer = (root.errorBuffer + line + "\n").slice(-root.maxErrorChars)
        }
        onStarted: root.processStarted = true
        onExited: exitCode => root.finish(exitCode)
    }

    Timer {
        id: watchdog
        interval: root.timeoutMs
        repeat: false
        onTriggered: {
            root.stopRequest("Z.ai lookup timed out. Try again.");
        }
    }
}
