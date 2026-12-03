import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const widget = readFileSync(new URL("../OpenTrackerBarWidget.qml", import.meta.url), "utf8");
const pane = readFileSync(new URL("../AntigravityPane.qml", import.meta.url), "utf8");

function method(name) {
    const start = pane.indexOf(`function ${name}(`);
    assert.notEqual(start, -1);
    const open = pane.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < pane.length; i++) {
        if (pane[i] === "{") depth++;
        if (pane[i] === "}" && --depth === 0) return pane.slice(start, i + 1);
    }
    throw new Error(`Unclosed ${name}`);
}

test("Antigravity is a lazy provider tab with its own on-demand pane", () => {
    assert.match(widget, /"id": "antigravity",\s*"label": "Antigravity",\s*"logo": "antigravity"/);
    assert.match(widget, /id: antigravityPaneLoader[\s\S]*?source: Qt\.resolvedUrl\("AntigravityPane\.qml"\)[\s\S]*?item\.providerMarkComponent = antigravityProviderMark/);
    assert.match(pane, /command: \["opentracker", "fetch", "antigravity"\]/);
    assert.match(pane, /objectName: "antigravityRefresh"/);
    assert.doesNotMatch(pane, /onActiveChanged:.*refresh/);
    assert.match(pane, /contentHeight: content\.implicitHeight \+ Theme\.spacingM \* 2/);
    assert.doesNotMatch(pane, /Timer\s*\{[^}]*repeat:\s*true/s);
    assert.match(pane, /outputBuffer\.length \+ data\.length > 65536/);
    assert.match(pane, /timedOut \|\| awaitingExit/);
    assert.match(pane, /fetchProcess\.signal\(15\)/);
    assert.doesNotMatch(pane, /signal\(9\)/);
    assert.match(pane, /visible: !root\.safe && !root\.loading && !root\.status/);
});

test("Antigravity accepts only experimental grouped 5-hour and weekly windows", () => {
    const safeUsage = vm.runInNewContext(`(${method("safeUsage")})`);
    const safe = safeUsage({ experimental: true, groups: [
        { label: "Model A", windows: [{ id: "5h", usedPercent: 28, resetsAt: "2026-10-01T00:00:00Z" }, { id: "monthly", usedPercent: 90 }, { id: "weekly", usedPercent: "4" }, { id: "weekly", usedPercent: -1 }, { id: "5h", usedPercent: 101 }] },
        { label: "Model B", windows: [{ id: "weekly", usedPercent: 61 }] },
        { label: "No data", windows: [{ id: "5h", usedPercent: 101 }] }
    ] });
    assert.deepEqual(JSON.parse(JSON.stringify(safe)), { experimental: true, groups: [
        { label: "Model A", windows: [{ id: "5h", usedPercent: 28, resetsAt: "2026-10-01T00:00:00Z" }] },
        { label: "Model B", windows: [{ id: "weekly", usedPercent: 61 }] }
    ] });
    assert.equal(safeUsage({ experimental: false, groups: [] }), null);
    assert.equal(safeUsage({ experimental: true, groups: "unknown" }), null);
    assert.throws(() => safeUsage({ experimental: true, groups: [{ label: "broken", windows: null }] }));
    assert.throws(() => safeUsage({ experimental: true, groups: [{ label: " ", windows: [] }] }));
    const failureMessage = vm.runInNewContext(`(${method("failureMessage")})`);
    assert.match(failureMessage("unknown provider", true), /Update it/);
    assert.match(failureMessage("requires agy 1.5.22 or later", true), /Update Antigravity CLI/);
    assert.match(failureMessage("agy was not found", true), /Install Antigravity CLI/);
    assert.match(failureMessage("failed to start process", true), /could not start/);
    assert.match(failureMessage("sign-in required", true), /sign-in/);
    assert.match(failureMessage("unsupported measurements", true), /supported usage measurements/);
    assert.match(failureMessage("context deadline exceeded", true), /timed out/);
    assert.match(failureMessage("private token data", true), /^Could not load Antigravity usage/);
    assert.doesNotMatch(pane, /text:.*errorBuffer|text:.*stderr/i);
});
