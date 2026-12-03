import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = readFileSync(new URL("../SubscriptionsPane.qml", import.meta.url), "utf8");

test("runs the unified read-only subscriptions command", () => {
    assert.match(source, /command: \["opentracker", "subscriptions", "all"\]/);
    assert.doesNotMatch(source, /opentracker", "login|opentracker", "fetch|stderr:\s*SplitParser/);
    assert.match(source, /property bool active: false/);
    assert.match(source, /property real availableHeight: 420/);
    assert.match(source, /implicitHeight: Math\.min\(contentColumn\.implicitHeight \+ Theme\.spacingM \* 2, heightCap, Math\.max\(0, availableHeight\)\)/);
});

test("accepts only safe provider rows and sorts by reported period end", () => {
    assert.match(source, /row\.provider !== "codex" && row\.provider !== "opencode-go"[\s\S]*?return\s*;/);
    assert.match(source, /typeof row\.activeUntil !== "string"[\s\S]*?row\.source !== "live" && row\.source !== "token"/);
    assert.match(source, /["']provider["']:\s*row\.provider/);
    assert.match(source, /result\.sort\(function\s*\(a, b\)\s*\{\s*return Date\.parse\(a\.activeUntil\) - Date\.parse\(b\.activeUntil\);\s*\}\)/);
    assert.doesNotMatch(source, /accountId|accountEmail|authIndex|billingPeriod|next payment|next-payment|payment date/i);
    assert.match(source, /"Period ends " \+ root\.dateLabel\(modelData\)/);
});

test("provider and renewal filters combine, and missing renewal data stays unknown", () => {
    assert.match(source, /var providerMatches = providerFilter === "all" \|\| row\.provider === providerFilter/);
    assert.match(source, /return providerMatches && renewalMatches/);
    assert.match(source, /row\.source === "live" && row\.willRenew === true/);
    assert.match(source, /row\.source === "live" && row\.willRenew === false/);
    assert.match(source, /row\.source !== "live" \|\| row\.willRenew === null/);
    assert.match(source, /row\.provider === "opencode-go" \? "Canceled · access continues until period end" : "Expires, no renewal"/);
    assert.match(source, /return "Renewal unknown"/);
});

test("valid partial output replaces rows and shows a warning on nonzero exit", () => {
    assert.match(source, /var nextRows = normalize\(JSON\.parse\(outputBuffer\)\)/);
    assert.match(source, /if \(exitCode !== 0 && !nextRows\.length\)/);
    assert.match(source, /if \(exitCode !== 0\) \{\s*rows = nextRows;\s*updatedAt = Date\.now\(\);\s*status = "Some subscription data is unavailable\. Showing the results that loaded\."/);
});

test("total failures keep older rows and mark them not current", () => {
    const fail = source.match(/function fail\(message\) \{([\s\S]*?)\n    \}/)?.[1];
    assert.ok(fail);
    assert.match(fail, /status = rows\.length \? "Not current\. " \+ message/);
    assert.doesNotMatch(fail, /rows\s*=/);
    assert.match(source, /rows = nextRows;[\s\S]*?updatedAt = Date\.now\(\)/);
});

test("renders neutral headings and offers provider and renewal filters", () => {
    assert.match(source, /text: "Subscriptions"/);
    assert.match(source, /providerLabel\(modelData\.provider\) \+ " " \+ \(index \+ 1\)/);
    assert.match(source, /"label": "All providers"[\s\S]*?"label": "Codex"[\s\S]*?"label": "OpenCode Go"/);
    assert.match(source, /"label": "All"[\s\S]*?"label": "Renewing"[\s\S]*?"label": "Ending"[\s\S]*?"label": "Unknown"/);
});

test("uses compact themed filter chips and an accessible icon refresh action", () => {
    assert.equal((source.match(/delegate: StyledButton/g) || []).length, 2);
    assert.equal((source.match(/color: root\.(?:filter|providerFilter) === modelData\.key \? Theme\.surfaceContainerHigh : "transparent"/g) || []).length, 2);
    assert.match(source, /height: Theme\.buttonHeightXS/);
    assert.match(source, /iconName: "refresh"[\s\S]*?tooltipText:[\s\S]*?Accessible\.name: tooltipText/);
    assert.doesNotMatch(source, /text: \(root\.(?:filter|providerFilter) === modelData\.key \? "• "/);
});

test("keeps subscription filters tucked under a header toggle beside refresh", () => {
    assert.match(source, /property bool filtersExpanded: false/);
    assert.match(source, /id: filterButton[\s\S]*?anchors\.right: refreshButton\.left[\s\S]*?iconName: "filter_list"[\s\S]*?Accessible\.name: tooltipText[\s\S]*?onClicked: root\.filtersExpanded = !root\.filtersExpanded/);
    assert.equal((source.match(/visible: root\.filtersExpanded/g) || []).length, 2);
    assert.match(source, /iconColor: root\.filtersExpanded \|\| root\.filter !== "all" \|\| root\.providerFilter !== "all" \? Theme\.primary : Theme\.surfaceVariantText/);
});
