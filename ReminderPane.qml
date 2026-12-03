import QtQuick
import Quickshell
import Quickshell.Io
import qs.Common
import qs.DCommon.Widgets as DCommonWidgets
import qs.Widgets

Item {
    id: root

    // The host owns and persists both opt-in settings in its per-install DMS storage.
    property bool active: false
    property bool remindersEnabled: false
    property bool historyRecordingEnabled: false
    property real availableHeight: 420
    property int pollIntervalMs: 10 * 60 * 1000
    property int requestTimeoutMs: 20 * 1000
    property int maxOutputChars: 65536
    property string outputBuffer: ""
    property string status: "Reminders are off."
    property bool loading: false
    property bool awaitingExit: false
    property bool processStarted: false
    property bool timedOut: false
    property var sentKeys: ({
    })
    property var sentKeyOrder: []
    property var pendingKeys: []
    property string identitySalt: Math.random().toString(36).slice(2) + Math.random().toString(36).slice(2)
    property var subscriptions: []
    property real subscriptionsObservedAt: 0
    property string resetOutputBuffer: ""
    property bool resetLoading: false
    property bool resetAwaitingExit: false
    property bool resetProcessStarted: false
    property bool resetTimedOut: false
    property var previousWindows: ({
    })
    property int reminderLeadMs: 24 * 60 * 60 * 1000
    property int resetReminderLeadMs: 15 * 60 * 1000
    property real resetTransitionMaxMs: 6 * 60 * 60 * 1000
    property real resetBaselineMaxLeadMs: 6 * 60 * 60 * 1000
    property int freshnessMs: 15 * 60 * 1000

    signal remindersEnabledChangedByUser(bool enabled)
    signal historyRecordingEnabledChangedByUser(bool enabled)

    function stableKey(value) {
        // Salt the process-local fingerprint. Never return or display the source ID.
        return Qt.md5(root.identitySalt + "|" + String(value));
    }

    function normalize(data) {
        if (!Array.isArray(data))
            throw new Error("Expected a list");

        var rows = [];
        data.slice(0, 100).forEach(function(row) {
            if (!row || typeof row !== "object" || Array.isArray(row) || typeof row.accountId !== "string" || !row.accountId.trim() || row.source !== "live" || row.exactDate !== true || row.accountVerified !== true || typeof row.activeUntil !== "string" || !root.validTimestamp(row.activeUntil) || (row.willRenew !== true && row.willRenew !== false))
                return ;

            rows.push({
                "key": root.stableKey(row.accountId),
                "at": row.activeUntil,
                "kind": row.willRenew ? "renewal" : "expiry"
            });
        });
        return rows;
    }

    function validTimestamp(value) {
        if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,9})?(Z|[+-]\d{2}:\d{2})$/.test(value) || !Number.isFinite(Date.parse(value)))
            return false;

        var datePart = value.slice(0, 19);
        var fields = [Number(value.slice(0, 4)), Number(value.slice(5, 7)) - 1, Number(value.slice(8, 10)), Number(value.slice(11, 13)), Number(value.slice(14, 16)), Number(value.slice(17, 19))];
        return new Date(Date.UTC(fields[0], fields[1], fields[2], fields[3], fields[4], fields[5])).toISOString().slice(0, 19) === datePart;
    }

    function timestampMs(value) {
        if (!root.validTimestamp(value))
            return NaN;

        return Date.parse(value.replace(/(\.\d{3})\d+(?=Z|[+-])/, "$1"));
    }

    function resetDecisions(report, now) {
        if (!root.historyRecordingEnabled || !root.remindersEnabled || !report || report.schemaVersion !== 1 || !Array.isArray(report.observations) || !Array.isArray(report.errors) || !Number.isFinite(now))
            return {
            "decisions": [],
            "next": root.previousWindows
        };

        var next = Object.assign({
        }, root.previousWindows);
        var decisions = [];
        report.observations.slice(0, 1000).forEach(function(observation) {
            var knownProvider = observation && ["opencode-go", "opencode-zen", "codex", "claude", "openrouter", "deepseek", "copilot"].indexOf(observation.provider) !== -1;
            if (!observation || typeof observation !== "object" || observation.experimental === true || !knownProvider || observation.transport !== "direct" || typeof observation.sourceId !== "string" || !/^v1-[a-f0-9]{64}$/.test(observation.sourceId) || !Array.isArray(observation.windows))
                return ;

            if (report.errors.some(function(error) {
                return error && error.provider === observation.provider && error.sourceId === observation.sourceId;
            }))
                return ;

            var observedAt = root.timestampMs(observation.observedAt);
            if (!Number.isFinite(observedAt) || observedAt > now || now - observedAt > root.freshnessMs)
                return ;

            observation.windows.slice(0, 50).forEach(function(window) {
                if (!window || typeof window !== "object" || typeof window.key !== "string" || !/^[A-Za-z0-9_-]{1,40}$/.test(window.key) || typeof window.usedPercent !== "number" || !Number.isFinite(window.usedPercent) || window.usedPercent < 0 || window.usedPercent > 100)
                    return ;

                var resetsAt = root.timestampMs(window.resetsAt);
                if (!Number.isFinite(resetsAt))
                    return ;

                var sourceKey = observation.provider + "|" + root.stableKey(observation.sourceId) + "|" + window.key;
                var previous = root.previousWindows[sourceKey];
                if (previous && observedAt <= previous.observedAt)
                    return ;

                var previousBoundaryBracketed = previous && previous.observedAt < previous.resetsAt && previous.resetsAt - previous.observedAt <= root.resetBaselineMaxLeadMs && previous.resetsAt <= observedAt && observedAt - previous.resetsAt <= root.resetTransitionMaxMs;
                if (previousBoundaryBracketed && resetsAt > previous.resetsAt && resetsAt > observedAt && window.usedPercent < previous.usedPercent) {
                    var passedKey = sourceKey + "|reset-passed|" + resetsAt;
                    if (!root.sentKeys[passedKey] && root.pendingKeys.indexOf(passedKey) === -1)
                        decisions.push({
                        "key": passedKey,
                        "kind": "reset-passed"
                    });

                } else if (resetsAt > now && resetsAt - now <= root.resetReminderLeadMs) {
                    var upcomingKey = sourceKey + "|reset-upcoming|" + resetsAt;
                    if (!root.sentKeys[upcomingKey] && root.pendingKeys.indexOf(upcomingKey) === -1)
                        decisions.push({
                        "key": upcomingKey,
                        "kind": "reset-upcoming"
                    });

                }
                next[sourceKey] = {
                    "resetsAt": resetsAt,
                    "usedPercent": window.usedPercent,
                    "observedAt": observedAt
                };
            });
        });
        var storedKeys = Object.keys(next);
        while (storedKeys.length > 1000)delete next[storedKeys.shift()]
        return {
            "decisions": decisions.slice(0, 100),
            "next": next
        };
    }

    function notificationArgs(due, resetDue) {
        if (!root.active || !root.remindersEnabled || !Array.isArray(due) || !Array.isArray(resetDue) || due.length + resetDue.length === 0 || (resetDue.length && !root.historyRecordingEnabled))
            return [];

        return ["dms", "notify", "-a", "OpenTrackerBar", "-u", "normal", "-i", "calendar", "OpenTrackerBar reminder", "A confirmed plan date or usage window event is due."];
    }

    function queueNotification(due, resetDue) {
        var args = notificationArgs(due, resetDue);
        if (!args.length || notifyProcess.running)
            return false;

        pendingKeys = due.map(function(item) {
            return item.key;
        }).concat(resetDue.map(function(item) {
            return item.key;
        }));
        return root.deliverNotification(args);
    }

    function deliverNotification(args) {
        if (!root.active || !root.remindersEnabled || notifyProcess.running || !Array.isArray(args) || args.length !== 10)
            return false;

        notifyProcess.command = args;
        notifyProcess.running = true;
        return true;
    }

    function dueReminders(now) {
        if (!root.remindersEnabled || !root.active || !Number.isFinite(now) || !root.subscriptionsObservedAt || now - root.subscriptionsObservedAt < 0 || now - root.subscriptionsObservedAt > root.freshnessMs)
            return [];

        var due = [];
        root.subscriptions.forEach(function(row) {
            var when = Date.parse(row.at.replace(/(\.\d{3})\d+(?=Z|[+-])/, "$1"));
            if (!Number.isFinite(when) || when < now || when - now > root.reminderLeadMs)
                return ;

            var key = row.key + "|" + row.kind + "|" + new Date(when).toISOString();
            if (root.sentKeys[key] || root.pendingKeys.indexOf(key) !== -1)
                return ;

            due.push({
                "key": key,
                "kind": row.kind
            });
        });
        return due;
    }

    function markPendingAsSent() {
        if (!root.active || !root.remindersEnabled) {
            root.pendingKeys = [];
            return ;
        }
        var next = Object.assign({
        }, root.sentKeys);
        var order = root.sentKeyOrder.slice();
        root.pendingKeys.forEach(function(key) {
            if (next[key])
                return ;

            next[key] = true;
            order.push(key);
        });
        while (order.length > 256)delete next[order.shift()]
        root.sentKeys = next;
        root.sentKeyOrder = order;
        root.pendingKeys = [];
    }

    function refresh() {
        if (!active || !remindersEnabled || loading || awaitingExit)
            return ;

        loading = true;
        timedOut = false;
        processStarted = false;
        outputBuffer = "";
        subscriptionsProcess.running = true;
        refreshResetHistory();
        if (subscriptionsProcess.running)
            watchdog.restart();
        else
            finish(-1);
    }

    function finish(exitCode) {
        watchdog.stop();
        if (timedOut || awaitingExit) {
            timedOut = false;
            awaitingExit = false;
            return ;
        }
        loading = false;
        if (exitCode !== 0 || !processStarted) {
            outputBuffer = "";
            status = "Could not check confirmed Codex plan dates.";
            return ;
        }
        try {
            var response = JSON.parse(outputBuffer);
            outputBuffer = "";
            subscriptions = normalize(response);
            response = null;
            subscriptionsObservedAt = Date.now();
            var due = dueReminders(subscriptionsObservedAt);
            if (due.length && active && remindersEnabled && !notifyProcess.running) {
                pendingKeys = due.map(function(item) {
                    return item.key;
                });
                queueNotification(due, []);
                status = "Checked confirmed Codex plan dates.";
            } else {
                status = "No confirmed Codex plan dates are within 24 hours.";
            }
        } catch (error) {
            outputBuffer = "";
            status = "OpenTracker returned subscription data this view cannot read.";
        }
    }

    function stopRequest() {
        timedOut = true;
        awaitingExit = true;
        loading = false;
        outputBuffer = "";
        status = "The subscription check timed out.";
        watchdog.stop();
        subscriptionsProcess.signal(9);
    }

    function refreshResetHistory() {
        if (!root.active || !root.remindersEnabled || !root.historyRecordingEnabled || root.resetLoading || root.resetAwaitingExit)
            return ;

        root.resetLoading = true;
        root.resetTimedOut = false;
        root.resetProcessStarted = false;
        root.resetOutputBuffer = "";
        root.resetProcessStart();
        if (root.resetProcessIsRunning())
            root.resetWatchdogRestart();
        else
            root.finishResetHistory(-1);
    }

    function finishResetHistory(exitCode) {
        root.resetWatchdogStop();
        if (root.resetTimedOut || root.resetAwaitingExit) {
            root.resetTimedOut = false;
            root.resetAwaitingExit = false;
            return ;
        }
        root.resetLoading = false;
        if ((exitCode !== 0 && exitCode !== 1) || !root.resetProcessStarted || !root.active || !root.remindersEnabled || !root.historyRecordingEnabled) {
            root.resetOutputBuffer = "";
            return ;
        }
        try {
            var report = JSON.parse(root.resetOutputBuffer);
            root.resetOutputBuffer = "";
            var result = root.resetDecisions(report, Date.now());
            report = null;
            if (!result.decisions.length || root.queueNotification([], result.decisions))
                root.previousWindows = result.next;

        } catch (error) {
            root.resetOutputBuffer = "";
        }
    }

    function resetWatchdogStop() {
        resetWatchdog.stop();
    }

    function resetWatchdogRestart() {
        resetWatchdog.restart();
    }

    function resetProcessStart() {
        resetProcess.running = true;
    }

    function resetProcessIsRunning() {
        return resetProcess.running;
    }

    function stopResetRequest() {
        resetTimedOut = true;
        resetAwaitingExit = true;
        resetLoading = false;
        resetOutputBuffer = "";
        resetWatchdog.stop();
        resetProcess.signal(9);
    }

    implicitHeight: Math.min(content.implicitHeight + Theme.spacingM * 2, 420, Math.max(0, availableHeight))
    onActiveChanged: {
        if (active && remindersEnabled) {
            refresh();
        } else if (!active) {
            poll.stop();
            outputBuffer = "";
            resetOutputBuffer = "";
            if (notifyProcess.running)
                notifyProcess.signal(9);

            if (resetProcess.running)
                resetProcess.signal(9);

            pendingKeys = [];
        }
    }
    onRemindersEnabledChanged: {
        if (active && remindersEnabled) {
            refresh();
        } else {
            poll.stop();
            outputBuffer = "";
            resetOutputBuffer = "";
            if (notifyProcess.running)
                notifyProcess.signal(9);

            if (resetProcess.running)
                resetProcess.signal(9);

            pendingKeys = [];
            status = "Reminders are off.";
        }
    }
    onHistoryRecordingEnabledChanged: {
        if (active && remindersEnabled && historyRecordingEnabled) {
            refreshResetHistory();
        } else if (resetProcess.running) {
            resetOutputBuffer = "";
            resetProcess.signal(9);
        }
    }

    Column {
        id: content

        x: Theme.spacingM
        y: Theme.spacingM
        width: parent.width - Theme.spacingM * 2
        spacing: Theme.spacingS

        StyledText {
            width: parent.width
            text: "Plan reminders"
            font.pixelSize: Theme.fontSizeMedium
            font.weight: Font.Medium
            color: Theme.surfaceText
        }

        DCommonWidgets.DToggle {
            width: parent.width
            objectName: "remindersOptIn"
            checked: root.remindersEnabled
            text: "Enable Codex plan reminders"
            description: "Checks confirmed subscription dates every 10 minutes while this panel is open."
            descriptionColor: Theme.surfaceVariantText
            Accessible.name: "Enable Codex plan reminders"
            onToggled: (value) => {
                return root.remindersEnabledChangedByUser(value);
            }
        }

        DCommonWidgets.DToggle {
            width: parent.width
            objectName: "historyOptIn"
            checked: root.historyRecordingEnabled
            text: "Allow usage history recording"
            description: "Also enables reset checks. Fresh verified usage data is recorded locally."
            descriptionColor: Theme.surfaceVariantText
            Accessible.name: "Allow usage history recording"
            onToggled: (value) => {
                return root.historyRecordingEnabledChangedByUser(value);
            }
        }

        Row {
            width: parent.width
            spacing: Theme.spacingS

            DCommonWidgets.DButton {
                text: root.loading ? "Checking…" : "Check now"
                enabled: root.remindersEnabled && !root.loading && !root.awaitingExit
                onClicked: root.refresh()
            }

            StyledText {
                width: Math.max(0, parent.width - 100)
                text: root.status
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                wrapMode: Text.WordWrap
            }

        }

        StyledText {
            width: parent.width
            text: "Account IDs stay out of the panel and local history. With both options on, fresh direct usage data is recorded locally to check reset times. Proxy and unidentified usage rows are skipped. This panel never starts payment, login, or reset flows."
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
            wrapMode: Text.WordWrap
        }

    }

    Process {
        id: subscriptionsProcess

        command: ["opentracker", "subscriptions", "codex"]
        onStarted: root.processStarted = true
        onExited: (exitCode) => {
            return root.finish(exitCode);
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.timedOut || root.awaitingExit)
                    return ;

                if (root.outputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopRequest();
                    return ;
                }
                root.outputBuffer += data;
            }
        }

    }

    Process {
        id: notifyProcess

        command: ["dms", "notify", "-a", "OpenTrackerBar", "-u", "normal", "-i", "calendar", "Codex plan reminder", "A confirmed Codex plan date is approaching."]
        onStarted: root.markPendingAsSent()
        onExited: root.pendingKeys = []
    }

    Process {
        id: resetProcess

        command: ["opentracker", "fetch", "all", "--format", "normalized", "--record-history"]
        onStarted: root.resetProcessStarted = true
        onExited: (exitCode) => {
            return root.finishResetHistory(exitCode);
        }

        stdout: SplitParser {
            splitMarker: ""
            onRead: (data) => {
                if (root.resetTimedOut || root.resetAwaitingExit || !root.active || !root.remindersEnabled || !root.historyRecordingEnabled)
                    return ;

                if (root.resetOutputBuffer.length + data.length > root.maxOutputChars) {
                    root.stopResetRequest();
                    return ;
                }
                root.resetOutputBuffer += data;
            }
        }

    }

    Timer {
        id: poll

        interval: Math.max(5 * 60 * 1000, Math.min(root.pollIntervalMs, 15 * 60 * 1000))
        repeat: true
        running: root.active && root.remindersEnabled
        onTriggered: {
            root.refresh();
            root.refreshResetHistory();
        }
    }

    Timer {
        id: watchdog

        interval: Math.max(1000, Math.min(root.requestTimeoutMs, 30 * 1000))
        repeat: false
        onTriggered: root.stopRequest()
    }

    Timer {
        id: resetWatchdog

        interval: Math.max(1000, Math.min(root.requestTimeoutMs, 30 * 1000))
        repeat: false
        onTriggered: root.stopResetRequest()
    }

}
