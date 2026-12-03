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
        if (!Array.isArray(data))
            throw new Error("Expected a list");

        var item = data.find(function(entry) {
            return entry && typeof entry === "object" && !Array.isArray(entry) && entry.provider === "deepseek";
        });
        if (!item || !item.usage || typeof item.usage !== "object" || Array.isArray(item.usage))
            throw new Error("Missing usage");

        if (!Array.isArray(item.usage.balances))
            throw new Error("Missing balances");

        if (item.usage.available !== undefined && typeof item.usage.available !== "boolean")
            throw new Error("Invalid availability");

        var balances = item.usage.balances.map(function(balance) {
            if (!balance || typeof balance !== "object" || (balance.currency !== "USD" && balance.currency !== "CNY") || typeof balance.total !== "string" || !/^-?\d+(?:\.\d+)?$/.test(balance.total))
                throw new Error("Invalid balance");

            var result = {
                "currency": balance.currency,
                "total": balance.total
            };
            ["granted", "toppedUp"].forEach(function(key) {
                if (balance[key] !== undefined) {
                    if (typeof balance[key] !== "string" || !/^-?\d+(?:\.\d+)?$/.test(balance[key]))
                        throw new Error("Invalid balance detail");

                    result[key] = balance[key];
                }
            });
            return result;
        });
        return {
            "available": item.usage.available,
            "balances": balances
        };
    }

    function normalizeReport(report) {
        if (!report || report.schemaVersion !== 1 || !Array.isArray(report.observations) || !Array.isArray(report.errors))
            throw new Error("Invalid normalized report");

        var observation = report.observations.find(function(entry) {
            return entry && entry.provider === "deepseek";
        });
        if (!observation || (observation.sourceId !== null && (typeof observation.sourceId !== "string" || !/^v1-[0-9a-f]{64}$/.test(observation.sourceId))) || typeof observation.observedAt !== "string" || !Number.isFinite(Date.parse(observation.observedAt)))
            throw new Error("Invalid snapshot metadata");

        var balancesByCurrency = {
        };
        (observation.amounts || []).forEach(function(amount) {
            if (!amount || amount.kind !== "balance" || (amount.currency !== "USD" && amount.currency !== "CNY") || typeof amount.value !== "string" || !/^-?\d+(?:\.\d+)?$/.test(amount.value))
                return ;

            var balance = balancesByCurrency[amount.currency] || {
                "currency": amount.currency
            };
            if (amount.period === undefined || amount.period === "")
                balance.total = amount.value;
            else if (amount.period === "granted")
                balance.granted = amount.value;
            else if (amount.period === "topped_up")
                balance.toppedUp = amount.value;
            balancesByCurrency[amount.currency] = balance;
        });
        var balances = ["USD", "CNY"].map(function(currency) {
            return balancesByCurrency[currency];
        }).filter(function(balance) {
            return !!balance && balance.total !== undefined;
        });
        return {
            "usage": {
                "available": observation.billing && typeof observation.billing.available === "boolean" ? observation.billing.available : undefined,
                "balances": balances
            },
            "sourceId": observation.sourceId || "",
            "observedAt": observation.observedAt
        };
    }

    function matchingFailureSource(report) {
        if (!report || !Array.isArray(report.errors))
            return "";

        var failure = report.errors.find(function(entry) {
            return entry && entry.provider === "deepseek";
        });
        return failure && typeof failure.sourceId === "string" && /^v1-[0-9a-f]{64}$/.test(failure.sourceId) ? failure.sourceId : "";
    }

    function reportFailure(message, report) {
        var failedSource = matchingFailureSource(report);
        loading = false;
        if (usage && sourceId && failedSource === sourceId) {
            stale = true;
            status = "Showing stale balance from " + Qt.formatDateTime(new Date(Date.parse(observedAt)), "d MMM, h:mm AP") + ". " + message;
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
        status = "Loading DeepSeek balance…";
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
            var message = "Could not load DeepSeek balance. Check your API key and try again.";
            if (!processStarted)
                message = "OpenTracker CLI could not start. Install or update it, then try again.";
            else if (/unknown command|unknown subcommand|unknown provider/.test(output))
                message = "DeepSeek needs a newer OpenTracker CLI. Update it, then retry.";
            else if (/keyring.*locked|locked.*keyring|keychain.*locked/.test(output))
                message = "Your system keyring is locked. Unlock it, then retry.";
            else if (/permission denied|access denied|unauthorized|forbidden|\b401\b|\b403\b/.test(output))
                message = "DeepSeek rejected access. Check your API key and permissions.";
            else if (/\b429\b|rate.?limit/.test(output))
                message = "DeepSeek is rate-limiting requests. Wait a moment, then retry.";
            else if (/\b5\d\d\b|server error|service unavailable/.test(output))
                message = "DeepSeek is having a service problem. Try again later.";
            else if (/timeout|timed out|network|connection|dns|resolve host/.test(output))
                message = "Could not reach DeepSeek. Check your connection and retry.";
            else if (/not configured|not logged in|no credentials/.test(output))
                message = "DeepSeek is not configured. Run opentracker login deepseek, then retry.";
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
            reportFailure("OpenTracker returned invalid DeepSeek balance data. Update it, then retry.", report);
        }
    }

    function balanceLabel(balance) {
        var label = balance.total + " " + balance.currency;
        if (balance.granted !== undefined)
            label += " · granted " + balance.granted;

        if (balance.toppedUp !== undefined)
            label += " · topped up " + balance.toppedUp;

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
                        text: "DeepSeek"
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }

                }

                DankActionButton {
                    id: refreshButton

                    objectName: "deepseekRefresh"
                    iconName: loading ? "progress_activity" : "refresh"
                    iconSize: Theme.iconSizeSmall
                    buttonSize: Theme.buttonHeightXS
                    iconColor: Theme.surfaceText
                    backgroundColor: "transparent"
                    tooltipText: loading ? "Refreshing DeepSeek balance" : "Refresh DeepSeek balance"
                    Accessible.name: tooltipText
                    enabled: !loading && !awaitingExit
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    onClicked: root.refresh()
                }

            }

            StyledText {
                objectName: "deepseekUnavailable"
                visible: !!root.usage && root.usage.balances.length === 0
                width: parent.width
                text: "No balance report is available."
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
            }

            StyledText {
                objectName: "deepseekInsufficient"
                visible: !!root.usage && root.usage.balances.length > 0 && root.usage.available === false
                width: parent.width
                text: root.usage && root.usage.available === false ? "DeepSeek reports insufficient balance for API calls." : "The reported balance is exhausted or below zero."
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.error
            }

            Repeater {
                model: root.usage ? root.usage.balances : []

                delegate: Column {
                    required property var modelData

                    width: contentColumn.width
                    spacing: 4

                    StyledText {
                        width: parent.width
                        text: modelData.currency
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                    }

                    StyledText {
                        objectName: "deepseekBalance"
                        width: parent.width
                        text: root.balanceLabel(modelData)
                        wrapMode: Text.WordWrap
                        font.pixelSize: Theme.fontSizeMedium
                        color: Number(modelData.total) === 0 ? Theme.error : Theme.surfaceText
                    }

                }

            }

            StyledText {
                objectName: "deepseekStatus"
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

        command: ["opentracker", "fetch", "deepseek", "--format", "normalized", "--include-source"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => {
            return root.finish(exitCode);
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest("DeepSeek returned too much data to display. Update OpenTracker, then retry.");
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
        onTriggered: root.stopRequest("DeepSeek lookup timed out. Try again.")
    }

}
