import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../ZaiPane.qml", import.meta.url), "utf8");

function qmlFunction(name) {
    const marker = `function ${name}(`;
    const start = source.indexOf(marker);
    assert.notEqual(start, -1, `missing ${name}`);
    const bodyStart = source.indexOf("{", start);
    let depth = 0;
    for (let i = bodyStart; i < source.length; i++) {
        if (source[i] === "{") depth++;
        if (source[i] === "}" && --depth === 0) return source.slice(start, i + 1);
    }
    throw new Error(`unterminated ${name}`);
}

function makePane() {
    const context = vm.createContext({ Array, Number, String, Date, JSON, Math, Error, Qt: { formatDateTime: () => "test timestamp" } });
    const normalize = qmlFunction("normalize").replace(/^function normalize/, "normalize: function");
    const normalizeReport = qmlFunction("normalizeReport").replace(/^function normalizeReport/, "normalizeReport: function");
    const matchingFailureSource = qmlFunction("matchingFailureSource").replace(/^function matchingFailureSource/, "matchingFailureSource: function");
    const reportFailure = qmlFunction("reportFailure").replace(/^function reportFailure/, "reportFailure: function").replace("matchingFailureSource(report)", "this.matchingFailureSource(report)").replace("watchdog.stop()", "this.watchdog.stop()").replace(/\b(loading|usage|sourceId|observedAt|stale|status)\b/g, "this.$1").replace("Showing this.stale", "Showing stale").replace("Showing stale this.usage", "Showing stale usage");
    const stopRequest = qmlFunction("stopRequest").replace(/^function stopRequest/, "stopRequest: function").replace("watchdog.stop()", "this.watchdog.stop()").replace("fetchProcess.signal(9)", "this.fetchProcess.signal(9)").replace("fetchProcess.running = false", "this.fetchProcess.running = false").replace(/\b(timedOut|awaitingExit|loading|usage|sourceId|observedAt|stale|status)\b/g, "this.$1");
    const windowLabel = qmlFunction("windowLabel").replace(/^function windowLabel/, "windowLabel: function");
    return vm.runInContext(`({${normalize}, ${normalizeReport}, ${matchingFailureSource}, ${reportFailure}, ${stopRequest}, ${windowLabel}})`, context);
}

test("keeps reported zero usage and does not invent reset dates", () => {
    const pane = makePane();
    const usage = pane.normalize([{ provider: "zai", usage: { fiveHour: { usedPercent: 0 }, weekly: { usedPercent: "0" } } }]);
    assert.equal(usage.fiveHour.usedPercent, 0);
    assert.equal(usage.weekly.usedPercent, 0);
    assert.equal(pane.windowLabel(usage.fiveHour), "0% used");
    assert.doesNotMatch(pane.windowLabel(usage.weekly), /reset/i);
});

test("rejects missing provider data and malformed usage windows", () => {
    const pane = makePane();
    for (const data of [
        [],
        [{ provider: "zai", usage: {} }],
        [{ provider: "zai", usage: { fiveHour: { usedPercent: "" } } }],
        [{ provider: "zai", usage: { weekly: { usedPercent: "NaN" } } }],
        [{ provider: "zai", usage: { fiveHour: { usedPercent: 101 } } }]
    ]) assert.throws(() => pane.normalize(data));
});

test("normalizes public windows and requires a verified source ID", () => {
    const pane = makePane();
    const sourceId = `v1-${"d".repeat(64)}`;
    const result = pane.normalizeReport({ schemaVersion: 1, observations: [{ provider: "zai", sourceId, observedAt: "2026-12-03T09:00:00Z", windows: [{ key: "fiveHour", usedPercent: 0 }, { key: "weekly", usedPercent: 45, resetsAt: "2026-12-05T00:00:00Z" }] }], errors: [] });
    assert.equal(result.sourceId, sourceId);
    assert.equal(result.usage.fiveHour.usedPercent, 0);
    assert.equal(result.usage.weekly.usedPercent, 45);
    assert.throws(() => pane.normalizeReport({ schemaVersion: 1, observations: [{ provider: "zai", sourceId: null }], errors: [] }));
});
test("keeps only allowlisted normalized Z.ai plans and accepts a null identity", () => {
    const pane = makePane();
    const observation = (plan) => pane.normalizeReport({ schemaVersion: 1, observations: [{ provider: "zai", sourceId: null, observedAt: "2026-12-03T09:00:00Z", billing: { plan }, windows: [{ key: "weekly", usedPercent: 10 }] }], errors: [] });
    assert.equal(observation("pro").usage.plan, "pro");
    assert.equal(observation("enterprise").usage.plan, "");
    assert.equal(observation("pro").sourceId, "");
});

test("retains old usage only for a matching failed source", () => {
    const pane = makePane();
    const sourceId = `v1-${"e".repeat(64)}`;
    assert.equal(pane.matchingFailureSource({ errors: [{ provider: "zai", sourceId }] }), sourceId);
    const matching = { usage: { weekly: { usedPercent: 25 } }, sourceId, observedAt: "2026-12-03T09:00:00Z", stale: false, loading: true, status: "", matchingFailureSource: pane.matchingFailureSource, watchdog: { stop() {} } };
    pane.reportFailure.call(matching, "Fetch failed.", { errors: [{ provider: "zai", sourceId }] });
    assert.equal(matching.usage.weekly.usedPercent, 25);
    assert.equal(matching.stale, true);
    assert.match(matching.status, /stale usage from test timestamp/);
    const missing = { ...matching, usage: { weekly: { usedPercent: 25 } }, sourceId, stale: false };
    pane.reportFailure.call(missing, "Fetch failed.", { errors: [{ provider: "zai", sourceId: null }] });
    assert.equal(missing.usage, null);
});

test("timeout and output-limit stops clear all retained usage immediately", () => {
    const pane = makePane();
    for (const reason of ["Z.ai lookup timed out. Try again.", "Z.ai returned too much data to display."]) {
        const state = { timedOut: false, awaitingExit: false, loading: true, usage: { weekly: { usedPercent: 1 } }, sourceId: `v1-${"f".repeat(64)}`, observedAt: "2026-12-03T09:00:00Z", stale: true, status: "", watchdog: { stop() {} }, fetchProcess: { signal() {} } };
        pane.stopRequest.call(state, reason);
        assert.equal(state.usage, null);
        assert.equal(state.sourceId, "");
        assert.equal(state.observedAt, "");
        assert.equal(state.stale, false);
        assert.equal(state.awaitingExit, true);
    }
});

test("displays only the reported usage and reset, and gives a safe login instruction", () => {
    assert.match(source, /Run opentracker login zai, then retry\./);
    assert.match(source, /function windowLabel\(value\)[\s\S]*?Math\.round\(value\.usedPercent\) \+ "% used"/);
    assert.doesNotMatch(source, /windowMinutes >= 60|windowMinutes \+ "-minute"/);
    assert.match(source, /"--format", "normalized", "--include-source"/);
    assert.match(source, /Showing stale usage from/);
    assert.match(source, /radius: Theme\.cornerRadius[\s\S]*?color: Theme\.surfaceContainerHigh/);
    assert.match(source, /DankActionButton[\s\S]*?tooltipText:[\s\S]*?Accessible\.name:/);
    assert.doesNotMatch(source, /icons\/zai\.svg|MultiEffect/);
    assert.match(source, /color: Theme\.surfaceText/);
});

test("waits for the timed-out process to exit before allowing another fetch", () => {
    assert.match(source, /if \(loading \|\| awaitingExit\)\s*return\s*;/);
    assert.match(source, /if \(timedOut \|\| awaitingExit\)\s*\{\s*timedOut = false;\s*awaitingExit = false;\s*return\s*;/);
    assert.match(source, /awaitingExit = true;[\s\S]*?fetchProcess\.signal\(9\)/);
});

test("caps captured stdout and stderr", () => {
    assert.match(source, /property int maxOutputChars: 65536/);
    assert.match(source, /root\.outputBuffer\.length \+ data\.length > root\.maxOutputChars/);
    assert.match(source, /slice\(-root\.maxErrorChars\)/);
    assert.match(source, /usage = null;\s+sourceId = "";\s+observedAt = "";\s+stale = false;\s+status = message;/);
});
