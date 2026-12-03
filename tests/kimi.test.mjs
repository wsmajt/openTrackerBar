import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../KimiPane.qml", import.meta.url), "utf8");

function qmlFunction(name) {
    const start = source.indexOf(`function ${name}(`);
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
    const context = vm.createContext({ Array, Number, String, Date, JSON, Math, Error, Object, Qt: { formatDateTime: () => "reset time" } });
    const normalize = qmlFunction("normalize").replace(/^function normalize/, "normalize: function");
    const windowLabel = qmlFunction("windowLabel").replace(/^function windowLabel/, "windowLabel: function");
    return vm.runInContext(`({${normalize}, ${windowLabel}})`, context);
}

test("accepts only the experimental Kimi windows and keeps reported zero usage", () => {
    const pane = makePane();
    const usage = pane.normalize([{ provider: "kimi", usage: { experimental: true, windows: [
        { id: "5h", used_percent: 0 },
        { id: "7d", used_percent: 51.5, reset_at: "2026-03-01T00:00:00Z" },
        { id: "month_total", used_percent: 100 },
        { id: "month_code", used_percent: 24 }
    ] } }]);
    assert.deepEqual(JSON.parse(JSON.stringify(usage.windows.map(window => [window.id, window.label]))), [
        ["5h", "5-hour"], ["7d", "7-day"], ["month_total", "Monthly total"], ["month_code", "Monthly code"]
    ]);
    assert.equal(pane.windowLabel(usage.windows[0]), "0% used");
    assert.equal(pane.windowLabel(usage.windows[1]), "52% used · resets reset time");
});

test("rejects guessed, duplicate, malformed, or non-experimental usage", () => {
    const pane = makePane();
    const cases = [
        [],
        [{ provider: "kimi", usage: { windows: [{ id: "5h", used_percent: 1 }] } }],
        [{ provider: "kimi", usage: { experimental: true, windows: [] } }],
        [{ provider: "kimi", usage: { experimental: true, windows: [{ id: "week", used_percent: 1 }] } }],
        [{ provider: "kimi", usage: { experimental: true, windows: [{ id: "5h", used_percent: "1" }] } }],
        [{ provider: "kimi", usage: { experimental: true, windows: [{ id: "5h", used_percent: 101 }] } }],
        [{ provider: "kimi", usage: { experimental: true, windows: [{ id: "5h", used_percent: 1 }, { id: "5h", used_percent: 2 }] } }],
        [{ provider: "kimi", usage: { experimental: true, windows: [{ id: "5h", used_percent: 1, reset_at: " " }] } }]
    ];
    for (const data of cases) assert.throws(() => pane.normalize(data));
});

test("uses the separate Kimi key hint only before data, bounded fetch, and no raw stderr", () => {
    assert.match(source, /OPENTRACKER_KIMI_ACCESS_TOKEN/);
  assert.match(source, /Moonshot/);
  assert.match(source, /objectName: "kimiSetupHint"\s*visible: !root\.usage/);
    assert.match(source, /command: \["opentracker", "fetch", "kimi"\]/);
    assert.match(source, /onActiveChanged:[\s\S]*?active && !attempted/);
    assert.match(source, /property int maxOutputChars: 65536/);
    assert.match(source, /property int timeoutMs: 30000/);
    assert.doesNotMatch(source, /stderr:|errorBuffer|process\.env|Moonshot.*key/i);
    assert.match(source, /active: false/);
    assert.match(source, /property real availableHeight/);
    assert.match(source, /property real implicitHeight/);
  assert.match(source, /radius: Theme\.cornerRadius[\s\S]*?color: Theme\.surfaceContainerHigh/);
  assert.match(source, /DankActionButton[\s\S]*?tooltipText:[\s\S]*?Accessible\.name:/);
  assert.doesNotMatch(source, /icons\/kimi\.svg|MultiEffect/);
});

test("waits for timed-out processes to exit before allowing another fetch", () => {
    assert.match(source, /if \(loading \|\| awaitingExit\)\s*return\s*;/);
    assert.match(source, /if \(timedOut \|\| awaitingExit\)\s*\{\s*timedOut = false;\s*awaitingExit = false;\s*return\s*;/);
    assert.match(source, /awaitingExit = true;[\s\S]*?fetchProcess\.signal\(9\)/);
});
