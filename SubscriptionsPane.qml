import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.DCommon.Widgets as DCommonWidgets
import qs.Widgets

Item {
    id: root

    property bool active: false
    property real availableHeight: 420
    property var rows: []
    property string filter: "all"
    property string providerFilter: "all"
    property bool filtersExpanded: false
    property bool loading: false
    property bool attempted: false
    property bool processStarted: false
    property bool timedOut: false
    property bool awaitingExit: false
    property string status: ""
    property string outputBuffer: ""
    property real updatedAt: 0
    property int maxOutputChars: 65536
    property int timeoutMs: 35000
    readonly property real heightCap: 420

    function normalize(data) {
        if (!Array.isArray(data))
            throw new Error("Expected a list");

        var result = [];
        data.forEach(function(row) {
            if (!row || typeof row !== "object" || Array.isArray(row) || (row.provider !== "codex" && row.provider !== "opencode-go"))
                return ;

            if (typeof row.activeUntil !== "string" || !Number.isFinite(Date.parse(row.activeUntil)) || (row.source !== "live" && row.source !== "token"))
                throw new Error("Invalid subscription row");

            if (row.willRenew !== undefined && row.willRenew !== null && typeof row.willRenew !== "boolean")
                throw new Error("Invalid renewal state");

            result.push({
                "provider": row.provider,
                "activeUntil": row.activeUntil,
                "willRenew": typeof row.willRenew === "boolean" ? row.willRenew : null,
                "source": row.source
            });
        });
        result.sort(function(a, b) {
            return Date.parse(a.activeUntil) - Date.parse(b.activeUntil);
        });
        return result;
    }

    function visibleRows() {
        return rows.filter(function(row) {
            var providerMatches = providerFilter === "all" || row.provider === providerFilter;
            var renewalMatches = filter === "all" || (filter === "renewing" && row.source === "live" && row.willRenew === true) || (filter === "ending" && row.source === "live" && row.willRenew === false) || (filter === "unknown" && (row.source !== "live" || row.willRenew === null));
            return providerMatches && renewalMatches;
        });
    }

    function providerLabel(provider) {
        return provider === "opencode-go" ? "OpenCode Go" : "Codex";
    }

    function dateLabel(row) {
        return Qt.formatDateTime(new Date(row.activeUntil), "d MMM yyyy");
    }

    function renewalLabel(row) {
        if (row.source === "live" && row.willRenew === true)
            return "Confirmed to renew";

        if (row.source === "live" && row.willRenew === false)
            return row.provider === "opencode-go" ? "Canceled · access continues until period end" : "Expires, no renewal";

        return "Renewal unknown";
    }

    function refresh() {
        if (loading || awaitingExit)
            return ;

        attempted = true;
        loading = true;
        timedOut = false;
        processStarted = false;
        outputBuffer = "";
        status = "Checking subscription details…";
        subscriptionsProcess.running = true;
        if (subscriptionsProcess.running)
            watchdog.restart();
        else
            fail("OpenTracker CLI could not start. Install or update it, then try again.");
    }

    function fail(message) {
        loading = false;
        status = rows.length ? "Not current. " + message : message;
        watchdog.stop();
    }

    function stopRequest() {
        timedOut = true;
        awaitingExit = true;
        loading = false;
        status = rows.length ? "Not current. The lookup timed out. Showing the last results." : "Subscription lookup timed out. Try again.";
        watchdog.stop();
        subscriptionsProcess.signal(9);
    }

    function finish(exitCode) {
        if (timedOut || awaitingExit) {
            timedOut = false;
            awaitingExit = false;
            return ;
        }
        watchdog.stop();
        loading = false;
        try {
            var nextRows = normalize(JSON.parse(outputBuffer));
            if (exitCode !== 0 && !nextRows.length) {
                fail(!processStarted ? "OpenTracker CLI could not start. Install or update it, then try again." : "Could not check subscriptions. Try again.");
                return ;
            }
            if (exitCode !== 0) {
                rows = nextRows;
                updatedAt = Date.now();
                status = "Some subscription data is unavailable. Showing the results that loaded.";
                return ;
            }
            rows = nextRows;
            updatedAt = Date.now();
            status = nextRows.length ? "" : "No subscriptions found.";
        } catch (error) {
            fail("OpenTracker returned subscription data this view cannot read. Update it, then try again.");
        }
    }

    implicitHeight: Math.min(contentColumn.implicitHeight + Theme.spacingM * 2, heightCap, Math.max(0, availableHeight))
    onActiveChanged: {
        if (active && !attempted && !loading)
            refresh();

    }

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
                height: Math.max(headerRow.implicitHeight, refreshButton.height, filterButton.height)

                Row {
                    id: headerRow

                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    spacing: Theme.spacingS

                    StyledText {
                        text: "Subscriptions"
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Medium
                        color: Theme.surfaceText
                        anchors.verticalCenter: parent.verticalCenter
                    }

                }

                DankActionButton {
                    id: filterButton

                    anchors.right: refreshButton.left
                    anchors.rightMargin: Theme.spacingXS
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "filter_list"
                    iconSize: Theme.iconSizeSmall
                    buttonSize: Theme.buttonHeightXS
                    iconColor: root.filtersExpanded || root.filter !== "all" || root.providerFilter !== "all" ? Theme.primary : Theme.surfaceVariantText
                    backgroundColor: "transparent"
                    tooltipText: root.filtersExpanded ? "Hide filters" : "Show filters"
                    Accessible.name: tooltipText
                    Accessible.checked: root.filtersExpanded
                    onClicked: root.filtersExpanded = !root.filtersExpanded
                }

                DankActionButton {
                    id: refreshButton

                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    iconName: "refresh"
                    iconSize: Theme.iconSizeSmall
                    buttonSize: Theme.buttonHeightXS
                    iconColor: Theme.surfaceVariantText
                    backgroundColor: "transparent"
                    tooltipText: root.loading ? "Checking subscriptions" : root.awaitingExit ? "Stopping subscription check" : root.rows.length ? "Refresh subscriptions" : "Check subscriptions"
                    Accessible.name: tooltipText
                    enabled: !root.loading && !root.awaitingExit
                    onClicked: root.refresh()
                }

            }

            Row {
                width: parent.width
                spacing: Theme.spacingXS
                visible: root.filtersExpanded

                Repeater {
                    model: [{
                        "key": "all",
                        "label": "All"
                    }, {
                        "key": "renewing",
                        "label": "Renewing"
                    }, {
                        "key": "ending",
                        "label": "Ending"
                    }, {
                        "key": "unknown",
                        "label": "Unknown"
                    }]

                    delegate: StyledButton {
                        required property var modelData

                        height: Theme.buttonHeightXS
                        width: filterLabel.implicitWidth + Theme.spacingS * 2
                        color: root.filter === modelData.key ? Theme.surfaceContainerHigh : "transparent"
                        radius: Theme.cornerRadius
                        Accessible.name: modelData.label
                        Accessible.selected: root.filter === modelData.key
                        onClicked: root.filter = modelData.key

                        StateLayer {
                            control: parent
                            stateColor: Theme.surfaceText
                            transitionDuration: 150
                        }

                        StyledText {
                            id: filterLabel

                            anchors.centerIn: parent
                            text: modelData.label
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }

                    }

                }

            }

            Row {
                width: parent.width
                spacing: Theme.spacingXS
                visible: root.filtersExpanded

                Repeater {
                    model: [{
                        "key": "all",
                        "label": "All providers"
                    }, {
                        "key": "codex",
                        "label": "Codex"
                    }, {
                        "key": "opencode-go",
                        "label": "OpenCode Go"
                    }]

                    delegate: StyledButton {
                        required property var modelData

                        height: Theme.buttonHeightXS
                        width: providerLabel.implicitWidth + Theme.spacingS * 2
                        color: root.providerFilter === modelData.key ? Theme.surfaceContainerHigh : "transparent"
                        radius: Theme.cornerRadius
                        Accessible.name: modelData.label
                        Accessible.selected: root.providerFilter === modelData.key
                        onClicked: root.providerFilter = modelData.key

                        StateLayer {
                            control: parent
                            stateColor: Theme.surfaceText
                            transitionDuration: 150
                        }

                        StyledText {
                            id: providerLabel

                            anchors.centerIn: parent
                            text: modelData.label
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceText
                        }

                    }

                }

            }

            StyledText {
                visible: !!root.status
                width: parent.width
                text: root.status
                wrapMode: Text.WordWrap
                font.pixelSize: Theme.fontSizeSmall
                color: root.loading ? Theme.surfaceVariantText : (root.rows.length ? Theme.warning : Theme.surfaceVariantText)
            }

            Repeater {
                model: root.visibleRows()

                delegate: Rectangle {
                    required property var modelData
                    required property int index

                    width: contentColumn.width
                    height: rowColumn.implicitHeight + Theme.spacingS * 2
                    radius: 8
                    color: Theme.surfaceContainer

                    Column {
                        id: rowColumn

                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        anchors.leftMargin: Theme.spacingS
                        anchors.rightMargin: Theme.spacingS
                        spacing: 3

                        StyledText {
                            width: parent.width
                            text: root.providerLabel(modelData.provider) + " " + (index + 1)
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: Theme.surfaceText
                            elide: Text.ElideRight
                        }

                        StyledText {
                            width: parent.width
                            text: "Period ends " + root.dateLabel(modelData)
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.surfaceVariantText
                        }

                        StyledText {
                            width: parent.width
                            text: root.renewalLabel(modelData)
                            font.pixelSize: Theme.fontSizeSmall
                            color: modelData.source === "live" && modelData.willRenew !== null ? Theme.surfaceVariantText : Theme.warning
                            wrapMode: Text.WordWrap
                        }

                    }

                }

            }

        }

    }

    Process {
        id: subscriptionsProcess

        command: ["opentracker", "subscriptions", "all"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => {
            return root.finish(exitCode);
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest();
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
        onTriggered: root.stopRequest()
    }

}
