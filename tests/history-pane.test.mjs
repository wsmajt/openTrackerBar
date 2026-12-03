import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const qml = readFileSync(new URL("../HistoryPane.qml", import.meta.url), "utf8");

function qmlFunction(name) {
    const marker = `function ${name}(`;
    const start = qml.indexOf(marker);
    assert.notEqual(start, -1, `missing ${name}`);
    const open = qml.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < qml.length; i++) {
        if (qml[i] === "{") depth++;
        if (qml[i] === "}" && --depth === 0)
            return new Function(`return (${qml.slice(start, i + 1)});`)();
    }
    throw new Error(`unterminated ${name}`);
}

const normalize = qmlFunction("normalize");
const sourceGroups = qmlFunction("sourceGroups");
const comparisons = qmlFunction("comparisons");
const recordingWasPartial = qmlFunction("recordingWasPartial");

test("accepts versioned history observations and keeps only the last 14 days", () => {
    const now = Date.now();
    const result = normalize({ schemaVersion: 1, observations: [
        { provider: "sample", sourceId: "secret-id", observedAt: new Date(now - 13 * 86400000).toISOString(), windows: [{ key: "week", usedPercent: 12 }], amounts: [{ kind: "balance", currency: "USD", value: "20" }] },
        { provider: "sample", sourceId: "secret-id", observedAt: new Date(now - 86400000).toISOString(), windows: [{ key: "week", usedPercent: 14 }], amounts: [{ kind: "balance", currency: "USD", value: "18" }] },
        { provider: "sample", sourceId: "old", observedAt: new Date(now - 15 * 86400000).toISOString() },
    ] });
    assert.equal(result.length, 2);
    assert.throws(() => normalize({ schemaVersion: 2, observations: [] }));
});

test("compares windows and amounts within one source without exposing IDs or combining currencies", () => {
    const rows = normalize({ schemaVersion: 1, observations: [
        { provider: "sample", sourceId: "opaque-secret", observedAt: new Date(Date.now() - 1000).toISOString(), windows: [{ key: "week", usedPercent: 30 }], amounts: [{ kind: "balance", currency: "USD", value: "5" }, { kind: "balance", currency: "EUR", value: "8" }] },
        { provider: "sample", sourceId: "opaque-secret", observedAt: new Date().toISOString(), windows: [{ key: "week", usedPercent: 35 }], amounts: [{ kind: "balance", currency: "USD", value: "4" }, { kind: "balance", currency: "EUR", value: "7" }] },
    ] });
    const groups = sourceGroups(rows);
    assert.equal(groups[0].label.includes("opaque-secret"), false);
    const values = comparisons(groups[0]);
    assert.deepEqual(values.map(x => x.current), ["35%", "4 USD", "7 EUR"]);
    assert.deepEqual(values.map(x => x.previous), ["30%", "5 USD", "8 EUR"]);
    assert.match(qml, /command: \["opentracker", "history"\]/);
    assert.match(qml, /No saved history yet\. Select Record now/);
});

test("Record now uses explicit normalized recording and reloads history after partial results", () => {
    assert.equal(recordingWasPartial(0, { errors: [], observations: [{ provider: "ok" }] }), false);
    assert.equal(recordingWasPartial(0, { errors: [{ provider: "missed" }], observations: [{ provider: "ok" }] }), true);
    assert.equal(recordingWasPartial(1, { errors: [{ provider: "missed" }], observations: [{ provider: "ok" }] }), true);
    assert.match(qml, /command: \["opentracker", "fetch", "all", "--format", "normalized", "--record-history"\]/);
    assert.match(qml, /function finishRecord\(exitCode\)[\s\S]*?partialRecord = recordingWasPartial\(exitCode, document\);[\s\S]*?refresh\(false\);/);
    assert.match(qml, /Some providers could not be recorded\. Showing saved history where available\./);
    assert.match(qml, /Providers do not all confirm a unique account identity\. Proxy rows are not recorded\./);
    assert.doesNotMatch(qml, /onActiveChanged:[^\n]*recordNow/);
});

test("amount categories stay explicit and never call balances spend", () => {
    const rows = normalize({ schemaVersion: 1, observations: [
        { provider: "sample", observedAt: new Date(Date.now() - 1000).toISOString(), amounts: [{ kind: "balance", currency: "USD", value: "100" }] },
    ] });
    const result = comparisons(sourceGroups(rows)[0]);
    assert.equal(result[0].label, "balance · USD");
    assert.equal(result[0].previous, "No earlier reading");
    assert.doesNotMatch(qml, /balance.*spend/i);
});
