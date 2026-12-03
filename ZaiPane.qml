import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.DCommon.Widgets as DCommonWidgets
import qs.Widgets

Item {
    id: root

    property bool active: false
    property Component providerMarkComponent: null
    property real availableHeight: 420
    property bool loading: false
    property var usage: null
    property string sourceId: ""
    property string observedAt: ""
    property bool stale: false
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

    function normalize(data) {
        function windowValue(value) {
            if (!value || typeof value !== "object" || Array.isArray(value))
                return null;

            var percent = value.usedPercent;
            if ((typeof percent !== "number" && typeof percent !== "string") || String(percent).trim() === "" || !Number.isFinite(Number(percent)) || Number(percent) < 0 || Number(percent) > 100)
                return null;

            var result = {
                "usedPercent": Number(percent)
            };
            if (typeof value.resetsAt === "string" && value.resetsAt.trim())
                result.resetsAt = value.resetsAt;

            if (typeof value.windowMinutes === "number" && Number.isFinite(value.windowMinutes) && value.windowMinutes > 0)
                result.windowMinutes = value.windowMinutes;

            return result;
        }

        if (!Array.isArray(data))
            throw new Error("Expected a list");

        var item = data.find(function(entry) {
            return entry && typeof entry === "object" && !Array.isArray(entry) && entry.provider === "zai";
        });
        if (!item || !item.usage || typeof item.usage !== "object" || Array.isArray(item.usage))
            throw new Error("Missing usage");

        var fiveHour = windowValue(item.usage.fiveHour);
        var weekly = windowValue(item.usage.weekly);
        if (!fiveHour && !weekly)
            throw new Error("Missing usage windows");

        return {
            "plan": typeof item.usage.plan === "string" ? item.usage.plan : "",
            "fiveHour": fiveHour,
            "weekly": weekly
        };
    }

    function normalizeReport(report) {
        if (!report || report.schemaVersion !== 1 || !Array.isArray(report.observations) || !Array.isArray(report.errors))
            throw new Error("Invalid normalized report");

        var observation = report.observations.find(function(entry) {
            return entry && entry.provider === "zai";
        });
        if (!observation || (observation.sourceId !== null && (typeof observation.sourceId !== "string" || !/^v1-[0-9a-f]{64}$/.test(observation.sourceId))) || typeof observation.observedAt !== "string" || !Number.isFinite(Date.parse(observation.observedAt)))
            throw new Error("Invalid snapshot metadata");

        var plan = observation.billing && ["lite", "pro", "max"].indexOf(observation.billing.plan) >= 0 ? observation.billing.plan : "";
        var usage = {
            "plan": plan,
            "fiveHour": null,
            "weekly": null
        };
        (observation.windows || []).forEach(function(window) {
            if (!window || typeof window.usedPercent !== "number" || !Number.isFinite(window.usedPercent) || window.usedPercent < 0 || window.usedPercent > 100)
                return ;

            var value = {
                "usedPercent": window.usedPercent
            };
            if (typeof window.resetsAt === "string")
                value.resetsAt = window.resetsAt;

            if (window.key === "fiveHour")
                usage.fiveHour = value;

            if (window.key === "weekly")
                usage.weekly = value;

        });
        if (!usage.fiveHour && !usage.weekly)
            throw new Error("Missing usage windows");

        return {
            "usage": usage,
            "sourceId": observation.sourceId || "",
            "observedAt": observation.observedAt
        };
    }

    function matchingFailureSource(report) {
        if (!report || !Array.isArray(report.errors))
            return "";

        var failure = report.errors.find(function(entry) {
            return entry && entry.provider === "zai";
        });
        return failure && typeof failure.sourceId === "string" && /^v1-[0-9a-f]{64}$/.test(failure.sourceId) ? failure.sourceId : "";
    }

    function reportFailure(message, report) {
        var failedSource = matchingFailureSource(report);
        loading = false;
        if (usage && sourceId && failedSource === sourceId) {
            stale = true;
            status = "Showing stale usage from " + Qt.formatDateTime(new Date(Date.parse(observedAt)), "d MMM, h:mm AP") + ". " + message;
        } else {
            usage = null;
            sourceId = "";
            observedAt = "";
            stale = false;
            status = message;
        }
        watchdog.stop();
    }

    function refresh() {
        if (loading || awaitingExit)
            return ;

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
        sourceId = "";
        observedAt = "";
        stale = false;
        status = message;
        watchdog.stop();
    }

    function stopRequest(message) {
        timedOut = true;
        awaitingExit = true;
        loading = false;
        usage = null;
        sourceId = "";
        observedAt = "";
        stale = false;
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
            return ;
        }
        watchdog.stop();
        loading = false;
        if (exitCode !== 0) {
            var output = String(errorBuffer || "").toLowerCase();
            var message = "Could not load Z.ai usage. Check your API key and try again.";
            if (!processStarted)
                message = "OpenTracker CLI could not start. Install or update it, then try again.";
            else if (/unknown command|unknown subcommand|unknown provider/.test(output))
                message = "Z.ai needs a newer OpenTracker CLI. Update it, then retry.";
            else if (/not configured|not logged in|no credentials/.test(output))
                message = "Z.ai is not configured. Run opentracker login zai, then retry.";
            try {
                reportFailure(message, processStarted ? JSON.parse(outputBuffer) : null);
            } catch (error) {
                fail(message);
            }
            return ;
        }
        try {
            var result = normalizeReport(JSON.parse(outputBuffer));
            usage = result.usage;
            sourceId = result.sourceId;
            observedAt = result.observedAt;
            stale = false;
            status = "";
        } catch (error) {
            var report = null;
            try {
                report = JSON.parse(outputBuffer);
            } catch (parseError) {
            }
            reportFailure("OpenTracker returned Z.ai data this view cannot read. Update it, then retry.", report);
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

    implicitHeight: Math.min(contentColumn.implicitHeight + Theme.spacingM * 2, Math.max(0, availableHeight))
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

        Rectangle {
            width: flickable.width
            height: contentColumn.implicitHeight + Theme.spacingM * 2
            radius: Theme.cornerRadius
            color: Theme.surfaceContainerHigh
        }

        Column {
            id: contentColumn

            x: Theme.spacingM
            y: Theme.spacingM
            width: flickable.width - Theme.spacingM * 2
            spacing: Theme.spacingS

            Rectangle {
                width: parent.width
                height: Math.max(header.implicitHeight, refreshButton.height)
                color: "transparent"

                Row {
                    id: header

                    anchors.left: parent.left
                    anchors.right: refreshButton.left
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
                        text: "Z.ai"
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }

                    StyledText {
                        id: experimentalLabel

                        text: "Experimental"
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        anchors.verticalCenter: parent.verticalCenter
                    }
                }

                DankActionButton {
                        id: refreshButton

                        objectName: "zaiRefresh"
                        iconName: loading ? "progress_activity" : "refresh"
                        iconSize: Theme.iconSizeSmall
                        buttonSize: Theme.buttonHeightXS
                        iconColor: Theme.surfaceText
                        backgroundColor: "transparent"
                        tooltipText: loading ? "Refreshing Z.ai usage" : "Refresh Z.ai usage"
                        Accessible.name: tooltipText
                        enabled: !loading && !awaitingExit
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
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
                    model: root.usage ? [{
                        "label": "5-hour",
                        "value": root.usage.fiveHour
                    }, {
                        "label": "Weekly",
                        "value": root.usage.weekly
                    }].filter(function(entry) {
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
                            color: Theme.surfaceContainerHighest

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

        command: ["opentracker", "fetch", "zai", "--format", "normalized", "--include-source"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => {
            return root.finish(exitCode);
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest("Z.ai returned too much data to display. Update OpenTracker, then retry.");
                    return ;
                }
                root.outputBuffer += data;
            }
        }

        stderr: SplitParser {
            onRead: (line) => {
                return root.errorBuffer = (root.errorBuffer + line + "\n").slice(-root.maxErrorChars);
            }
        }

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
