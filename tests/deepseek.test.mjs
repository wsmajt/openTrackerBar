import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../DeepSeekPane.qml", import.meta.url), "utf8");
const icon = readFileSync(new URL("../icons/deepseek.svg", import.meta.url), "utf8");
function qmlFunction(name) {
  const start = source.indexOf(`function ${name}(`);
  assert.notEqual(start, -1, `missing ${name}`);
  const bodyStart = source.indexOf("{", start); let depth = 0;
  for (let i = bodyStart; i < source.length; i++) { if (source[i] === "{") depth++; if (source[i] === "}" && --depth === 0) return source.slice(start, i + 1); }
  throw new Error(`unterminated ${name}`);
}
function makePane() {
  const context = vm.createContext({ Array, Number, String, Error, Date, JSON, Qt: { formatDateTime: () => "test timestamp" } });
  const normalize = qmlFunction("normalize").replace(/^function normalize/, "normalize: function");
  const normalizeReport = qmlFunction("normalizeReport").replace(/^function normalizeReport/, "normalizeReport: function");
  const matchingFailureSource = qmlFunction("matchingFailureSource").replace(/^function matchingFailureSource/, "matchingFailureSource: function");
  const reportFailure = qmlFunction("reportFailure").replace(/^function reportFailure/, "reportFailure: function").replace("matchingFailureSource(report)", "this.matchingFailureSource(report)").replace("watchdog.stop()", "this.watchdog.stop()").replace(/\b(loading|usage|sourceId|observedAt|stale|status)\b/g, "this.$1").replace("Showing this.stale", "Showing stale");
  const stopRequest = qmlFunction("stopRequest").replace(/^function stopRequest/, "stopRequest: function").replace("watchdog.stop()", "this.watchdog.stop()").replace("fetchProcess.signal(9)", "this.fetchProcess.signal(9)").replace(/\b(timedOut|awaitingExit|loading|usage|sourceId|observedAt|stale|status)\b/g, "this.$1");
  const balanceLabel = qmlFunction("balanceLabel").replace(/^function balanceLabel/, "balanceLabel: function");
  return vm.runInContext(`({${normalize}, ${normalizeReport}, ${matchingFailureSource}, ${reportFailure}, ${stopRequest}, ${balanceLabel}})`, context);
}
test("preserves explicit unavailable state, zero, and negative exact balances", () => {
  const pane = makePane();
  const data = pane.normalize([{ provider: "deepseek", usage: { available: false, balances: [{ currency: "USD", total: "0.00", granted: "1.20", toppedUp: "0.00" }, { currency: "CNY", total: "-12.30" }] } }]);
  assert.equal(data.available, false);
  assert.equal(data.balances.length, 2);
  assert.equal(data.balances[0].total, "0.00");
  assert.equal(pane.balanceLabel(data.balances[0]), "0.00 USD · granted 1.20 · topped up 0.00");
  assert.equal(data.balances[1].total, "-12.30");
  assert.equal(data.balances[1].currency, "CNY");
});
test("distinguishes no report from malformed or missing balances", () => {
  const pane = makePane();
  const noReport = pane.normalize([{ provider: "deepseek", usage: { available: false, balances: [] } }]);
  assert.equal(noReport.available, false);
  assert.equal(noReport.balances.length, 0);
  for (const data of [[], [{ provider: "deepseek", usage: {} }], [{ provider: "deepseek", usage: { available: "false", balances: [] } }], [{ provider: "deepseek", usage: { balances: [{ currency: "USD", total: "NaN" }] } }]]) assert.throws(() => pane.normalize(data));
});
test("normalizes public snapshot amounts and requires a verified source ID", () => {
  const pane = makePane();
  const sourceId = `v1-${"a".repeat(64)}`;
  const normalized = pane.normalizeReport({ schemaVersion: 1, observations: [{ provider: "deepseek", sourceId, observedAt: "2026-12-03T09:00:00Z", amounts: [{ kind: "balance", value: "3.25", currency: "USD" }, { kind: "spend", value: "99", currency: "USD" }], billing: { available: false } }], errors: [] });
  assert.equal(normalized.sourceId, sourceId);
  assert.equal(normalized.usage.available, false);
  assert.deepEqual(JSON.parse(JSON.stringify(normalized.usage.balances)), [{ currency: "USD", total: "3.25" }]);
  assert.throws(() => pane.normalizeReport({ schemaVersion: 1, observations: [{ provider: "deepseek", sourceId: null, amounts: [] }], errors: [] }));
});
test("merges DeepSeek balance components and accepts success without identity", () => {
  const pane = makePane();
  const normalized = pane.normalizeReport({ schemaVersion: 1, observations: [{ provider: "deepseek", sourceId: null, observedAt: "2026-12-03T09:00:00Z", amounts: [
    { kind: "balance", currency: "USD", value: "2.50", period: "" },
    { kind: "balance", currency: "USD", value: "1.25", period: "granted" },
    { kind: "balance", currency: "USD", value: "0.50", period: "topped_up" },
    { kind: "balance", currency: "USD", value: "99", period: "unknown" },
    { kind: "balance", currency: "CNY", value: "bad", period: "" },
    { kind: "spend", currency: "USD", value: "10", period: "" }
  ] }], errors: [] });
  assert.equal(normalized.sourceId, "");
  assert.deepEqual(JSON.parse(JSON.stringify(normalized.usage.balances)), [{ currency: "USD", total: "2.50", granted: "1.25", toppedUp: "0.50" }]);
});
test("keeps old data only for an exact matching failure source", () => {
  const pane = makePane();
  const sourceId = `v1-${"b".repeat(64)}`;
  const matching = { errors: [{ provider: "deepseek", sourceId }] };
  assert.equal(pane.matchingFailureSource(matching), sourceId);
  const state = { usage: { balances: [{ currency: "USD", total: "1" }] }, sourceId, observedAt: "2026-12-03T09:00:00Z", stale: false, loading: true, status: "", matchingFailureSource: pane.matchingFailureSource, watchdog: { stop() {} } };
  pane.reportFailure.call(state, "Fetch failed.", matching);
  assert.equal(state.usage.balances[0].total, "1");
  assert.equal(state.stale, true);
  assert.match(state.status, /stale balance from test timestamp/);
  const changed = { ...state, usage: { balances: [{ currency: "USD", total: "1" }] }, sourceId, stale: false };
  pane.reportFailure.call(changed, "Fetch failed.", { errors: [{ provider: "deepseek", sourceId: `v1-${"c".repeat(64)}` }] });
  assert.equal(changed.usage, null);
  const unknown = { ...state, usage: { balances: [] }, sourceId, stale: false };
  pane.reportFailure.call(unknown, "Fetch failed.", { errors: [{ provider: "deepseek", sourceId: null }] });
  assert.equal(unknown.usage, null);
});
test("timeout and output-limit stops clear all retained readings immediately", () => {
  const pane = makePane();
  for (const reason of ["DeepSeek lookup timed out. Try again.", "DeepSeek returned too much data to display."]) {
    const state = { timedOut: false, awaitingExit: false, loading: true, usage: { balances: [{ currency: "USD", total: "1" }] }, sourceId: `v1-${"f".repeat(64)}`, observedAt: "2026-12-03T09:00:00Z", stale: true, status: "", watchdog: { stop() {} }, fetchProcess: { signal() {} } };
    pane.stopRequest.call(state, reason);
    assert.equal(state.usage, null);
    assert.equal(state.sourceId, "");
    assert.equal(state.observedAt, "");
    assert.equal(state.stale, false);
    assert.equal(state.awaitingExit, true);
  }
});
test("has logo and safe setup hint, bounds output and rejects stale exits", () => {
  assert.match(icon, /aria-label="DeepSeek"/); assert.doesNotMatch(icon, /<script|(?:href|src)="https?:/i);
  assert.match(source, /opentracker login deepseek/);
  assert.match(source, /"--format", "normalized", "--include-source"/);
  assert.match(source, /Showing stale balance from/);
  assert.match(source, /maskEnabled: true[\s\S]*?maskSource: deepSeekLogoMask/);
  assert.match(source, /maskThresholdMin: 0[\s\S]*?maskSpreadAtMin: 0/);
  assert.match(source, /color: Theme\.surfaceText/);
  assert.match(source, /maxOutputChars: 65536/); assert.match(source, /maxErrorChars: 4096/);
  assert.match(source, /if \(loading \|\| awaitingExit\)\s+return/);
  assert.match(source, /if \(timedOut \|\| awaitingExit\)\s*\{\s*timedOut = false;\s*awaitingExit = false;\s*return/);
  assert.match(source, /deepseekUnavailable/); assert.match(source, /deepseekBalance/);
  assert.match(source, /deepseekInsufficient/);
  for (const category of [/keyring\.\*locked/, /\\b429\\b/, /\\b5\\d\\d\\b/, /timeout\|timed out\|network/]) assert.match(source, category);
  assert.match(source, /No balance report is available/);
  assert.match(source, /DeepSeek reports insufficient balance for API calls/);
  assert.match(source, /visible: !!root\.usage && root\.usage\.balances\.length > 0 && root\.usage\.available === false/);
});
