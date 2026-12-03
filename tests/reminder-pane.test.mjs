import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = readFileSync(new URL("../ReminderPane.qml", import.meta.url), "utf8");
function qmlFunction(name, root) {
    const start = source.indexOf(`function ${name}(`);
    assert.notEqual(start, -1, `missing ${name}`);
    const open = source.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < source.length; i++) {
        if (source[i] === "{") depth++;
        if (source[i] === "}" && --depth === 0)
            return new Function("root", "Qt", `return (${source.slice(start, i + 1)});`)(root, { md5: value => createHash("md5").update(value).digest("hex") });
    }
    throw new Error(`unterminated ${name}`);
}
const root = {
    remindersEnabled: true,
    active: true,
    identitySalt: "test-process-salt",
    subscriptions: [],
    subscriptionsObservedAt: 0,
    freshnessMs: 15 * 60 * 1000,
    reminderLeadMs: 24 * 60 * 60 * 1000,
    historyRecordingEnabled: true,
    previousWindows: Object.create(null),
    resetReminderLeadMs: 15 * 60 * 1000,
    resetTransitionMaxMs: 6 * 60 * 60 * 1000,
    resetBaselineMaxLeadMs: 6 * 60 * 60 * 1000,
    sentKeys: Object.create(null),
    sentKeyOrder: [],
    pendingKeys: [],
    stableKey: value => qmlFunction("stableKey", root)(value)
};
const normalize = qmlFunction("normalize", root);
const dueReminders = qmlFunction("dueReminders", root);
const validTimestamp = qmlFunction("validTimestamp", root);
const notificationArgs = qmlFunction("notificationArgs", root);
root.validTimestamp = validTimestamp;
root.timestampMs = qmlFunction("timestampMs", root);
const resetDecisions = qmlFunction("resetDecisions", root);
root.resetDecisions = resetDecisions;
root.finishResetHistory = qmlFunction("finishResetHistory", root);
const now = Date.parse("2026-12-03T12:00:00Z");

test("only live subscription rows with explicit renewal state become reminders", () => {
    const rows = normalize([
        { accountId: "private-account-id", activeUntil: "2026-12-03T18:00:00.123456789Z", exactDate: true, accountVerified: true, source: "live", willRenew: true },
        { accountId: "date-only", activeUntil: "2026-12-03T18:00:00Z", exactDate: false, source: "live", willRenew: true },
        { accountId: "unverified-account", activeUntil: "2026-12-03T18:00:00Z", exactDate: true, source: "live", willRenew: true },
        { accountId: "token-account", activeUntil: "2026-12-03T18:00:00Z", source: "token", willRenew: true },
        { accountId: "unknown-state", activeUntil: "2026-12-03T18:00:00Z", source: "live" },
        { accountId: "", activeUntil: "2026-12-03T18:00:00Z", source: "live", willRenew: false },
    ]);
    assert.equal(rows.length, 1);
    assert.equal(rows[0].kind, "renewal");
    assert.equal(JSON.stringify(rows).includes("private-account-id"), false);
    assert.equal(JSON.stringify(rows).includes("accountId"), false);
    assert.equal(rows[0].at, "2026-12-03T18:00:00.123456789Z");
    assert.equal(rows[0].key.length > 0, true);
    assert.equal(validTimestamp("2026-02-31T12:00:00Z"), false);
});

test("dates must be upcoming and fall within the bounded reminder window", () => {
    root.subscriptionsObservedAt = now;
    root.subscriptions = [
        { key: "k1", at: "2026-12-03T13:00:00Z", kind: "renewal" },
        { key: "k2", at: "2026-12-05T13:00:00Z", kind: "expiry" },
        { key: "k3", at: "2026-12-03T11:00:00Z", kind: "expiry" },
    ];
    assert.deepEqual(dueReminders(now), [{ key: "k1|renewal|2026-12-03T13:00:00.000Z", kind: "renewal" }]);
});

test("deduplication stays in memory and rejects stale data or disabled opt-in", () => {
    root.sentKeys = Object.create(null);
    root.subscriptionsObservedAt = now;
    root.subscriptions = [{ key: "account-hash", at: "2026-12-03T13:00:00Z", kind: "expiry" }];
    const due = dueReminders(now);
    assert.deepEqual(due, [{ key: "account-hash|expiry|2026-12-03T13:00:00.000Z", kind: "expiry" }]);
    assert.deepEqual(notificationArgs(due, []), ["dms", "notify", "-a", "OpenTrackerBar", "-u", "normal", "-i", "calendar", "OpenTrackerBar reminder", "A confirmed plan date or usage window event is due."]);
    assert.deepEqual(notificationArgs([]), []);
    root.pendingKeys = due.map(item => item.key);
    qmlFunction("markPendingAsSent", root)();
    assert.deepEqual(dueReminders(now), []);
    root.subscriptionsObservedAt = now - root.freshnessMs - 1;
    assert.deepEqual(dueReminders(now), []);
    root.subscriptionsObservedAt = now;
    root.remindersEnabled = false;
    assert.deepEqual(dueReminders(now), []);
    root.remindersEnabled = true;
    root.historyRecordingEnabled = false;
    assert.deepEqual(notificationArgs([], [{key: "reset", kind: "reset-passed"}]), []);
    root.active = false;
    assert.deepEqual(notificationArgs(due, []), []);
});

test("reset reads require both opt-ins, direct verified identity, and never call other actions", () => {
    assert.match(source, /command: \["opentracker", "subscriptions", "codex"\]/);
    assert.match(source, /command: \["opentracker", "fetch", "all", "--format", "normalized", "--record-history"\]/);
    assert.match(source, /if \(!root\.active \|\| !root\.remindersEnabled \|\| !root\.historyRecordingEnabled \|\| root\.resetLoading/);
    assert.match(source, /running: root\.active && root\.remindersEnabled/);
    assert.match(source, /Math\.max\(5 \* 60 \* 1000, Math\.min\(root\.pollIntervalMs, 15 \* 60 \* 1000\)\)/);
    assert.match(source, /command: \["dms", "notify"/);
    assert.doesNotMatch(source, /command: .*accountId|text: .*accountId|console\.(log|warn|error).*accountId/);
    assert.match(source, /historyRecordingEnabled/);
    assert.match(source, /observation\.transport !== "direct"/);
    assert.match(source, /typeof observation\.sourceId !== "string"/);
    assert.match(source, /row\.exactDate !== true/);
    assert.match(source, /row\.accountVerified !== true/);
    assert.doesNotMatch(source, /"login"|"reset"|"payment"/i);
});

test("the recording process does not start without both persisted opt-ins", () => {
    let starts = 0;
    root.active = true;
    root.remindersEnabled = false;
    root.historyRecordingEnabled = true;
    root.resetLoading = false;
    root.resetAwaitingExit = false;
    root.resetProcessStart = () => { starts++; };
    root.resetProcessIsRunning = () => true;
    root.resetWatchdogRestart = () => {};
    const refresh = qmlFunction("refreshResetHistory", root);
    refresh();
    assert.equal(starts, 0);
    root.remindersEnabled = true;
    root.historyRecordingEnabled = false;
    refresh();
    assert.equal(starts, 0);
    root.historyRecordingEnabled = true;
    refresh();
    assert.equal(starts, 1);
});

test("upcoming reset needs a fresh direct observation and a passed reset needs a new, lower usage window", () => {
    const sourceId = `v1-${"a".repeat(64)}`;
    root.historyRecordingEnabled = true;
    root.remindersEnabled = true;
    root.previousWindows = Object.create(null);
    root.sentKeys = Object.create(null);
    root.pendingKeys = [];
    const report = (observedAt, resetsAt, usedPercent, extra = {}) => ({
        schemaVersion: 1,
        errors: extra.errors || [],
        observations: [{ provider: "codex", transport: "direct", sourceId, observedAt, windows: [{ key: "primary", resetsAt, usedPercent }], ...extra }]
    });
    let result = resetDecisions(report("2026-12-03T10:50:00Z", "2026-12-03T11:00:00Z", 73), Date.parse("2026-12-03T10:55:00Z"));
    assert.deepEqual(result.decisions.map(item => item.kind), ["reset-upcoming"]);
    root.previousWindows = result.next;
    result = resetDecisions(report("2026-12-03T11:05:00Z", "2026-12-03T13:00:00Z", 4), Date.parse("2026-12-03T11:06:00Z"));
    assert.deepEqual(result.decisions.map(item => item.kind), ["reset-passed"]);
    root.previousWindows = Object.create(null);
    result = resetDecisions(report("2026-12-03T11:05:00Z", "2026-12-03T13:00:00Z", 4, { transport: "cliproxyapi" }), Date.parse("2026-12-03T11:06:00Z"));
    assert.deepEqual(result.decisions, []);
    result = resetDecisions(report("2026-12-03T10:50:00Z", "2026-12-03T11:00:00Z", 73, { errors: [{provider: "codex", sourceId}] }), Date.parse("2026-12-03T10:55:00Z"));
    assert.deepEqual(result.decisions, []);
    result = resetDecisions({ schemaVersion: 1, errors: [], observations: [{ provider: "codex", transport: "direct", sourceId: null, observedAt: "2026-12-03T11:05:00Z", windows: [{ key: "primary", resetsAt: "2026-12-03T13:00:00Z", usedPercent: 4 }] }] }, Date.parse("2026-12-03T11:06:00Z"));
    assert.deepEqual(result.decisions, []);
    result = resetDecisions(report("2026-12-03T10:30:00Z", "2026-12-03T13:00:00Z", 4), Date.parse("2026-12-03T11:06:00Z"));
    assert.deepEqual(result.decisions, []);
    const experimental = report("2026-12-03T10:55:00Z", "2026-12-03T11:00:00Z", 73, { provider: "kimi", experimental: true });
    assert.deepEqual(resetDecisions(experimental, Date.parse("2026-12-03T10:56:00Z")).decisions, []);
    assert.deepEqual(resetDecisions(report("2026-12-03T10:55:00Z", "2026-12-03T11:00:00Z", 73, { provider: "unknown-provider" }), Date.parse("2026-12-03T10:56:00Z")).decisions, []);
});

test("reset baselines must be ordered, strictly newer, and bracket the old reset within six hours", () => {
    const sourceId = `v1-${"e".repeat(64)}`;
    const build = (observedAt, resetsAt, usedPercent) => ({
        schemaVersion: 1,
        errors: [],
        observations: [{ provider: "codex", transport: "direct", sourceId, observedAt, windows: [{ key: "primary", resetsAt, usedPercent }] }]
    });
    root.previousWindows = Object.create(null);
    const first = resetDecisions(build("2026-12-03T10:50:00Z", "2026-12-03T11:00:00Z", 70), Date.parse("2026-12-03T10:55:00Z"));
    root.previousWindows = first.next;
    const key = `codex|${root.stableKey(sourceId)}|primary`;

    let result = resetDecisions(build("2026-12-03T10:49:00Z", "2026-12-03T13:00:00Z", 3), Date.parse("2026-12-03T11:05:00Z"));
    assert.deepEqual(result.decisions, []);
    assert.equal(result.next[key].observedAt, Date.parse("2026-12-03T10:50:00Z"));

    result = resetDecisions(build("2026-12-03T10:50:00Z", "2026-12-03T13:00:00Z", 3), Date.parse("2026-12-03T11:05:00Z"));
    assert.deepEqual(result.decisions, []);

    root.previousWindows[key] = {observedAt: Date.parse("2026-12-03T11:01:00Z"), resetsAt: Date.parse("2026-12-03T11:00:00Z"), usedPercent: 70};
    result = resetDecisions(build("2026-12-03T11:05:00Z", "2026-12-03T13:00:00Z", 3), Date.parse("2026-12-03T11:06:00Z"));
    assert.deepEqual(result.decisions, []);

    root.previousWindows[key] = {observedAt: Date.parse("2026-12-03T10:50:00Z"), resetsAt: Date.parse("2026-12-03T11:00:00Z"), usedPercent: 70};
    result = resetDecisions(build("2026-12-03T11:05:00Z", "2026-12-03T11:04:00Z", 3), Date.parse("2026-12-03T11:06:00Z"));
    assert.deepEqual(result.decisions, []);

    root.previousWindows[key] = {observedAt: Date.parse("2026-12-03T10:50:00Z"), resetsAt: Date.parse("2026-12-03T11:00:00Z"), usedPercent: 70};
    result = resetDecisions(build("2026-12-03T17:01:00Z", "2026-12-03T20:00:00Z", 3), Date.parse("2026-12-03T17:02:00Z"));
    assert.deepEqual(result.decisions, []);

    root.previousWindows[key] = {observedAt: Date.parse("2026-12-02T10:00:00Z"), resetsAt: Date.parse("2026-12-03T11:00:00Z"), usedPercent: 70};
    result = resetDecisions(build("2026-12-03T11:05:00Z", "2026-12-03T13:00:00Z", 3), Date.parse("2026-12-03T11:06:00Z"));
    assert.deepEqual(result.decisions, []);
});

test("finishResetHistory accepts unrelated partial errors and queues one generic notification without sending in tests", () => {
    root.historyRecordingEnabled = true;
    root.remindersEnabled = true;
    root.active = true;
    root.previousWindows = Object.create(null);
    root.sentKeys = Object.create(null);
    root.pendingKeys = [];
    root.resetTimedOut = false;
    root.resetAwaitingExit = false;
    root.resetLoading = true;
    root.resetProcessStarted = true;
    const codexSource = `v1-${"c".repeat(64)}`;
    root.resetOutputBuffer = JSON.stringify({
        schemaVersion: 1,
        errors: [{ provider: "claude", sourceId: `v1-${"d".repeat(64)}`, code: "network" }],
        observations: [{
            provider: "codex", transport: "direct", sourceId: codexSource,
            observedAt: "2026-12-03T10:50:00Z",
            windows: [{ key: "primary", resetsAt: "2026-12-03T11:00:00Z", usedPercent: 73 }]
        }]
    });
    const previousNow = Date.now;
    Date.now = () => Date.parse("2026-12-03T10:55:00Z");
    let queued = null;
    root.resetWatchdogStop = () => {};
    root.queueNotification = (due, resetDue) => {
        const args = notificationArgs(due, resetDue);
        if (!args.length) return false;
        queued = {due, resetDue, args};
        return true;
    };
    try {
        qmlFunction("finishResetHistory", root)(1);
    } finally {
        Date.now = previousNow;
    }
    assert.deepEqual(queued.resetDue.map(item => item.kind), ["reset-upcoming"]);
    assert.deepEqual(queued.args, ["dms", "notify", "-a", "OpenTrackerBar", "-u", "normal", "-i", "calendar", "OpenTrackerBar reminder", "A confirmed plan date or usage window event is due."]);
    assert.equal(JSON.stringify(queued).includes(codexSource), false);
});
