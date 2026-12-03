import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const widget = readFileSync(new URL("../OpenTrackerBarWidget.qml", import.meta.url), "utf8");
const historyPane = readFileSync(new URL("../HistoryPane.qml", import.meta.url), "utf8");

test("auxiliary panes use exclusive selectors and retained dynamic loaders", () => {
    assert.match(widget, /objectName: "utilityMenuToggle"/);
    assert.match(widget, /objectName: "utilityMenu"/);
    assert.match(widget, /objectName: modelData\.id \+ "ViewToggle"/);
    assert.match(widget, /root\.selectExtraView\(modelData\.id\);[\s\S]*?contentWrapper\.utilityMenuOpen = false/);
    assert.doesNotMatch(widget.slice(widget.indexOf("id: providerTabRow"), widget.indexOf("id: providerTabScrollIndicator")), /"id": "subscriptions"|"id": "history"|"id": "reminders"/);
    for (const [view, file, objectName] of [
        ["copilot", "CopilotPane.qml", "copilotPane"],
        ["kimi", "KimiPane.qml", "kimiPane"],
        ["subscriptions", "SubscriptionsPane.qml", "standaloneSubscriptionsPane"],
        ["history", "HistoryPane.qml", "historyPane"],
        ["reminders", "ReminderPane.qml", "reminderPane"]
    ]) {
        assert.match(widget, new RegExp(`active: root\\.extraView === "${view}" \\|\\| status === Loader\\.Ready`));
        assert.ok(widget.includes(`Qt.resolvedUrl("${file}")`));
        assert.ok(widget.includes(`item.objectName = "${objectName}"`));
    }
    assert.match(widget, /readonly property bool standaloneViewActive:[^\n]*root\.extraView !== ""/);
    assert.match(widget, /function selectExtraView\(view\)[\s\S]*?root\.openRouterExpanded = false;[\s\S]*?root\.zaiExpanded = false;[\s\S]*?root\.deepSeekExpanded = false/);
    assert.match(widget, /function paneAvailableHeight\(loader\)[\s\S]*?mainCol\.children\.indexOf\(loader\)[\s\S]*?mainCol\.children\.slice\(0, index\)/);
    assert.match(widget, /item\.availableHeight = Qt\.binding\(function \(\) \{\s*return contentWrapper\.paneAvailableHeight\(historyPaneLoader\);\s*\}\)/);
    assert.match(historyPane, /objectName: "historyRecordNow"[\s\S]*?text: root\.recording \? "Recording…" : "Record now"/);
    assert.match(historyPane, /command: \["opentracker", "fetch", "all", "--format", "normalized", "--record-history"\]/);
    assert.doesNotMatch(widget, /record-history|function recordHistoryNow/);
});

test("ReminderPane settings follow persisted opt-ins and save user changes", () => {
    assert.match(widget, /item\.remindersEnabled = Qt\.binding\(function \(\) \{\s*return root\.pluginData && root\.pluginData\.remindersEnabled === true;\s*\}\)/);
    assert.match(widget, /item\.historyRecordingEnabled = Qt\.binding\(function \(\) \{\s*return root\.pluginData && root\.pluginData\.historyRecordingEnabled === true;\s*\}\)/);
    assert.match(widget, /onRemindersEnabledChangedByUser\(enabled\) \{\s*root\.savePluginSetting\("remindersEnabled", enabled\);\s*\}/);
    assert.match(widget, /onHistoryRecordingEnabledChangedByUser\(enabled\) \{\s*root\.savePluginSetting\("historyRecordingEnabled", enabled\);\s*\}/);
    assert.match(widget, /item\.active = Qt\.binding\(function \(\) \{\s*return reminderPaneLoader\.visible;\s*\}\)/);
});

test("compact Details targets a specific visible card from within the popup scope", () => {
    assert.match(widget, /id: accountFocusTimer[\s\S]*?accountCardsColumn\.children\.length[\s\S]*?accountCardsFlickable\.contentY = Math\.max\(0, card\.y - Theme\.spacingS\)/);
    assert.match(widget, /function focusAccount\(sourceId\)[\s\S]*?root\.pendingAccountFocus = sourceId;[\s\S]*?accountFocusTimer\.restart\(\)/);
    assert.match(widget, /onClicked: contentWrapper\.focusAccount\(root\.sourceIdOf\(modelData\)\)/);
});
