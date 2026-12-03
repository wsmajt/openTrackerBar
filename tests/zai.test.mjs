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
    const context = vm.createContext({ Array, Number, String, Date, JSON, Math, Error, Qt: { formatDateTime: () => "reset time" } });
    const normalize = qmlFunction("normalize").replace(/^function normalize/, "normalize: function");
    const windowLabel = qmlFunction("windowLabel").replace(/^function windowLabel/, "windowLabel: function");
    return vm.runInContext(`({${normalize}, ${windowLabel}})`, context);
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

test("displays only the reported usage and reset, and gives a safe login instruction", () => {
    assert.match(source, /Run opentracker login zai, then retry\./);
    assert.match(source, /function windowLabel\(value\)[\s\S]*?Math\.round\(value\.usedPercent\) \+ "% used"/);
    assert.doesNotMatch(source, /windowMinutes >= 60|windowMinutes \+ "-minute"/);
});

test("waits for the timed-out process to exit before allowing another fetch", () => {
    assert.match(source, /if \(loading \|\| awaitingExit\)\s*return;/);
    assert.match(source, /if \(timedOut \|\| awaitingExit\)\s*\{\s*timedOut = false;\s*awaitingExit = false;\s*return;/);
    assert.match(source, /awaitingExit = true;[\s\S]*?fetchProcess\.signal\(9\)/);
});

test("caps captured stdout and stderr", () => {
    assert.match(source, /property int maxOutputChars: 65536/);
    assert.match(source, /root\.outputBuffer\.length \+ data\.length > root\.maxOutputChars/);
    assert.match(source, /slice\(-root\.maxErrorChars\)/);
});
