import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const qml = readFileSync(new URL("../OpenTrackerBarWidget.qml", import.meta.url), "utf8");

function qmlFunction(name) {
    const marker = `function ${name}(`;
    const start = qml.indexOf(marker);
    assert.notEqual(start, -1, `missing ${name}`);
    const open = qml.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < qml.length; i++) {
        if (qml[i] === "{") depth++;
        if (qml[i] === "}" && --depth === 0) {
            return new Function("subscriptionsWatchdog", `return (${qml.slice(start, i + 1)});`)({ restart() {}, stop() {} });
        }
    }
    throw new Error(`unterminated ${name}`);
}

const semantics = qmlFunction("subscriptionSemantics");
const normalize = qmlFunction("normalizeSubscriptions");
const staleExit = qmlFunction("subscriptionExitIsStale");

test("renewal wording follows the source and actual boolean", () => {
    assert.deepEqual(semantics({ source: "live", willRenew: true }), { dateLabel: "Planned renewal", renewalLabel: "" });
    assert.deepEqual(semantics({ source: "live", willRenew: false }), { dateLabel: "Access until", renewalLabel: "Does not auto-renew" });
    assert.deepEqual(semantics({ source: "token", willRenew: true }), { dateLabel: "Period ends", renewalLabel: "Renewal unconfirmed" });
    assert.deepEqual(semantics({ source: "live" }), { dateLabel: "Period ends", renewalLabel: "Renewal unconfirmed" });
});

test("subscription account IDs stay available only for in-memory matching", () => {
    const rows = normalize([
        { accountId: "private-one", plan: "Plus", activeUntil: "2027-01-02T03:04:05Z", source: "live", willRenew: true, billingPeriod: "monthly" },
        { accountId: "private-two", activeUntil: "2027-02-02T03:04:05Z", source: "token" },
        { accountId: "bad", activeUntil: "not a date", source: "live" },
        { accountId: "bad-source", activeUntil: "2027-01-02T03:04:05Z", source: "other" },
    ]);
    assert.equal(rows.length, 2);
    assert.equal(rows[0].billingPeriod, "monthly");
    assert.equal(rows[1].willRenew, null);
    assert.equal(rows[0].accountId, "private-one");
    assert.match(qml, /codexRenewalsBySource: \(\{\}\)/);
    assert.doesNotMatch(qml, /savePluginSetting\([^\n]*codexRenewalsBySource|JSON\.stringify\([^\n]*codexRenewalsBySource/);
});

test("workspace rows remain distinct and only exact workspace matches attach to cards", () => {
    const rows = normalize([
        { accountId: "same-personal", plan: "Personal", activeUntil: "2027-01-02T03:04:05Z", source: "token" },
        { accountId: "same-personal", plan: "Personal", activeUntil: "2027-03-02T03:04:05Z", source: "live", willRenew: false },
    ]);
    assert.equal(rows.length, 2);
    assert.match(qml, /objectName: "accountRenewalDate"/);
    assert.match(qml, /matches\[accountId\] =/);
    assert.match(qml, /workspaceAccountId/);
    assert.doesNotMatch(qml, /subscriptionsToggle|subscriptionsPanel|subscriptionsPaneLoader/);
    assert.match(qml, /command: \["opentracker", "subscriptions", "codex"\]/);
    assert.match(qml, /subscriptionsSucceeded && Date\.now\(\) - root\.subscriptionsUpdatedAt < 15 \* 60 \* 1000/);
    assert.match(qml, /key !== "subscription"/);
    assert.match(qml, /root\.safeSubscription\(item\.usage && item\.usage\.subscription\)/);
});

test("timed-out process exits cannot complete a later query", () => {
    assert.equal(staleExit(true, true), true);
    assert.equal(staleExit(true, false), true);
    assert.equal(staleExit(false, true), true);
    assert.equal(staleExit(false, false), false);
    assert.match(qml, /if \(root\.subscriptionsAwaitingExit\)[\s\S]*?return;/);
    assert.match(qml, /if \(staleExit\)[\s\S]*?root\.subscriptionsTimedOut = false;[\s\S]*?return;/);
    assert.match(qml, /if \(procSubscriptions\.running\)\s+subscriptionsWatchdog\.restart\(\)/);
});

test("quota alert toggle is a compact accessible checked action", () => {
    const alertAction = qml.slice(qml.indexOf('objectName: "accountAlertMute"'), qml.indexOf("\n                                    }", qml.indexOf('objectName: "accountAlertMute"')));
    assert.match(alertAction, /iconName: root\.sourceAlertsMuted/);
    assert.match(alertAction, /tooltipText:/);
    assert.match(alertAction, /Accessible\.name: tooltipText \+ " for " \+ root\.sourceName/);
    assert.match(alertAction, /Accessible\.checked: root\.sourceAlertsMuted/);
    assert.match(alertAction, /onClicked: root\.setSourceAlertsMuted/);
    assert.ok(alertAction);
});
