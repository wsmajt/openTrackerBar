import QtQuick
import QtQuick.Effects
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
    property real implicitHeight: Math.min(contentColumn.implicitHeight + Theme.spacingM * 2, Math.max(0, availableHeight))
    property bool loading: false
    property var usage: null
    property string status: ""
    property string outputBuffer: ""
    property bool processStarted: false
    property bool attempted: false
    property bool timedOut: false
    property bool awaitingExit: false
    property int maxOutputChars: 65536
    property int timeoutMs: 30000

    function normalize(data) {
        if (!Array.isArray(data))
            throw new Error("Expected a list");

        var item = data.find(function(entry) {
            return entry && typeof entry === "object" && !Array.isArray(entry) && entry.provider === "kimi";
        });
        if (!item || !item.usage || typeof item.usage !== "object" || Array.isArray(item.usage) || item.usage.experimental !== true || !Array.isArray(item.usage.windows))
            throw new Error("Missing experimental usage");

        var labels = {
            "5h": "5-hour",
            "7d": "7-day",
            "month_total": "Monthly total",
            "month_code": "Monthly code"
        };
        var seen = {
        };
        var windows = [];
        item.usage.windows.forEach(function(value) {
            if (!value || typeof value !== "object" || Array.isArray(value) || !Object.prototype.hasOwnProperty.call(labels, value.id) || seen[value.id])
                throw new Error("Invalid usage window");

            var percent = value.used_percent;
            if (typeof percent !== "number" || !Number.isFinite(percent) || percent < 0 || percent > 100)
                throw new Error("Invalid usage percentage");

            seen[value.id] = true;
            var window = {
                "id": value.id,
                "label": labels[value.id],
                "usedPercent": percent
            };
            if (value.reset_at !== undefined) {
                if (typeof value.reset_at !== "string" || !value.reset_at.trim())
                    throw new Error("Invalid reset time");

                window.resetAt = value.reset_at;
            }
            windows.push(window);
        });
        if (windows.length === 0)
            throw new Error("Missing usage windows");

        return {
            "windows": windows
        };
    }

    function refresh() {
        if (loading || awaitingExit)
            return ;

        attempted = true;
        loading = true;
        timedOut = false;
        processStarted = false;
        outputBuffer = "";
        status = "Loading Kimi usage…";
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
        fetchProcess.signal(9);
    }

    function finish(exitCode) {
        if (timedOut || awaitingExit) {
            timedOut = false;
            awaitingExit = false;
            return ;
        }
        watchdog.stop();
        loading = false;
        if (exitCode !== 0) {
            fail(processStarted ? "Could not load Kimi usage. Check the Kimi Code access token and region, then try again." : "OpenTracker CLI could not start. Install or update it, then try again.");
            return ;
        }
        try {
            usage = normalize(JSON.parse(outputBuffer));
            status = "";
        } catch (error) {
            fail("OpenTracker returned Kimi data this view cannot read. Update it, then retry.");
        }
    }

    function windowLabel(value) {
        var label = Math.round(value.usedPercent) + "% used";
        if (value.resetAt) {
            var time = Date.parse(value.resetAt);
            if (Number.isFinite(time))
                label += " · resets " + Qt.formatDateTime(new Date(time), "d MMM, h:mm AP");

        }
        return label;
    }

    onActiveChanged: {
        if (active && !attempted && !loading && !usage)
            refresh();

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
                        text: "Kimi Code"
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    MultiEffect {
                        width: 20
                        height: 20
                        maskEnabled: true
                        anchors.verticalCenter: parent.verticalCenter

                        source: Rectangle {
                            width: 20
                            height: 20
                            color: Theme.surfaceText
                            layer.enabled: true
                        }

                        maskSource: Image {
                            width: 20
                            height: 20
                            source: Qt.resolvedUrl("icons/kimi.svg")
                            sourceSize.width: 20
                            sourceSize.height: 20
                            visible: false
                            layer.enabled: true
                        }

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

                    objectName: "kimiRefresh"
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    text: loading ? "Loading…" : awaitingExit ? "Stopping…" : usage ? "Refresh" : "Retry"
                    enabled: !loading && !awaitingExit
                    onClicked: root.refresh()
                }

            }

            StyledText {
                objectName: "kimiSetupHint"
                width: parent.width
                text: "Set OPENTRACKER_KIMI_ACCESS_TOKEN in your environment to use Kimi Code. This is separate from Moonshot API billing."
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }

            Repeater {
                model: root.usage ? root.usage.windows : []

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
                            text: root.windowLabel(modelData)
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
                            width: parent.width * Math.max(0, Math.min(100, modelData.usedPercent)) / 100
                            height: parent.height
                            radius: parent.radius
                            color: modelData.usedPercent >= 80 ? Theme.error : modelData.usedPercent >= 60 ? Theme.warning : Theme.success
                        }

                    }

                }

            }

            StyledText {
                objectName: "kimiStatus"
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

        command: ["opentracker", "fetch", "kimi"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => {
            return root.finish(exitCode);
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest("Kimi returned too much data to display. Update OpenTracker, then retry.");
                    return ;
                }
                root.outputBuffer += data;
            }
        }

    }

    Timer {
        id: watchdog

        interval: root.timeoutMs
        repeat: false
        onTriggered: root.stopRequest("Kimi lookup timed out. Try again.")
    }

}
