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
        if (!Array.isArray(data))
            throw new Error("Expected a list");

        var item = data.find(function(entry) {
            return entry && typeof entry === "object" && !Array.isArray(entry) && entry.provider === "copilot";
        });
        if (!item || !item.usage || typeof item.usage !== "object" || Array.isArray(item.usage))
            throw new Error("Missing usage");

        var period = item.usage.timePeriod;
        if (!period || typeof period !== "object" || Array.isArray(period) || !Number.isInteger(period.year) || period.year < 1 || !Number.isInteger(period.month) || period.month < 1 || period.month > 12)
            throw new Error("Invalid billing period");

        if (!Array.isArray(item.usage.usageItems))
            throw new Error("Missing usage items");

        var usageItems = item.usage.usageItems.map(function(entry) {
            if (!entry || typeof entry !== "object" || Array.isArray(entry))
                throw new Error("Invalid usage item");

            ["product", "sku", "model", "unitType"].forEach(function(key) {
                if (typeof entry[key] !== "string")
                    throw new Error("Invalid usage label");

            });
            ["grossQuantity", "discountQuantity", "netQuantity"].forEach(function(key) {
                if (typeof entry[key] !== "number" || !Number.isFinite(entry[key]) || entry[key] < 0)
                    throw new Error("Invalid usage quantity");

            });
            return {
                "product": entry.product,
                "sku": entry.sku,
                "model": entry.model,
                "unitType": entry.unitType,
                "grossQuantity": entry.grossQuantity,
                "discountQuantity": entry.discountQuantity,
                "netQuantity": entry.netQuantity
            };
        });
        return {
            "timePeriod": {
                "year": period.year,
                "month": period.month
            },
            "usageItems": usageItems
        };
    }

    function refresh() {
        if (loading || awaitingExit)
            return ;

        attempted = true;
        loading = true;
        usage = null;
        timedOut = false;
        processStarted = false;
        outputBuffer = "";
        errorBuffer = "";
        status = "Loading Copilot usage…";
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
        usage = null;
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
            var output = String(errorBuffer || "").toLowerCase();
            if (!processStarted)
                fail("OpenTracker CLI could not start. Install or update it, then try again.");
            else if (/unknown command|unknown subcommand|unknown provider/.test(output))
                fail("Copilot needs a newer OpenTracker CLI. Update it, then retry.");
            else if (/permission denied|access denied|unauthorized|forbidden|\b401\b|\b403\b/.test(output))
                fail("GitHub rejected access. Check your Copilot access token and permissions.");
            else if (/\b429\b|rate.?limit/.test(output))
                fail("GitHub is rate-limiting requests. Wait a moment, then retry.");
            else if (/\b5\d\d\b|server error|service unavailable/.test(output))
                fail("GitHub is having a service problem. Try again later.");
            else if (/timeout|timed out|network|connection|dns|resolve host/.test(output))
                fail("Could not reach GitHub. Check your connection and retry.");
            else if (/not configured|not logged in|no credentials/.test(output))
                fail("Copilot is not configured. Set OPENTRACKER_COPILOT_TOKEN, then retry.");
            else
                fail("Could not load Copilot usage. Check your setup and try again.");
            return ;
        }
        try {
            usage = normalize(JSON.parse(outputBuffer));
            status = "";
        } catch (error) {
            fail("OpenTracker returned invalid Copilot usage data. Update it, then retry.");
        }
    }

    function quantityLabel(value, unitType) {
        return Number(value).toFixed(2) + (unitType ? " " + unitType : "");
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
                        text: "Copilot"
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }

                }

                DankActionButton {
                    id: refreshButton

                    objectName: "copilotRefresh"
                    iconName: loading ? "progress_activity" : "refresh"
                    iconSize: Theme.iconSizeSmall
                    buttonSize: Theme.buttonHeightXS
                    iconColor: Theme.surfaceText
                    backgroundColor: "transparent"
                    tooltipText: loading ? "Refreshing Copilot usage" : "Refresh Copilot usage"
                    Accessible.name: tooltipText
                    enabled: !loading && !awaitingExit
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: root.refresh()
                }
            }

                StyledText {
                    objectName: "copilotPeriod"
                    visible: !!root.usage
                    width: parent.width
                    text: root.usage ? "Usage for " + root.usage.timePeriod.year + "-" + String(root.usage.timePeriod.month).padStart(2, "0") : ""
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }

                StyledText {
                    objectName: "copilotEmpty"
                    visible: !!root.usage && root.usage.usageItems.length === 0
                    width: parent.width
                    text: "No Copilot usage was reported for this period."
                    wrapMode: Text.WordWrap
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }

                Repeater {
                    model: root.usage ? root.usage.usageItems : []

                    delegate: Column {
                        required property var modelData

                        width: contentColumn.width
                        spacing: 3

                        StyledText {
                            width: parent.width
                            text: modelData.product + " · " + modelData.sku
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                            wrapMode: Text.WordWrap
                        }

                        StyledText {
                            objectName: "copilotUsageItem"
                            width: parent.width
                            text: modelData.model + " · " + root.quantityLabel(modelData.netQuantity, modelData.unitType)
                            font.pixelSize: Theme.fontSizeMedium
                            color: Theme.surfaceText
                            wrapMode: Text.WordWrap
                        }

                    }

                }

                StyledText {
                    objectName: "copilotStatus"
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

        command: ["opentracker", "fetch", "copilot"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => {
            return root.finish(exitCode);
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest("Copilot returned too much data to display. Update OpenTracker, then retry.");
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
        onTriggered: root.stopRequest("Copilot lookup timed out. Try again.")
    }

}
