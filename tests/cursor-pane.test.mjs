import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const widget = readFileSync(new URL("../OpenTrackerBarWidget.qml", import.meta.url), "utf8");
const pane = readFileSync(new URL("../CursorPane.qml", import.meta.url), "utf8");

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

test("Cursor pane loads only when selected and uses the existing theme-aware logo", () => {
    assert.match(widget, /"id": "cursor",\s*"label": "Cursor",\s*"logo": "cursor"/);
    assert.match(widget, /id: cursorPaneLoader[\s\S]*?source: Qt\.resolvedUrl\("CursorPane\.qml"\)[\s\S]*?item\.providerMarkComponent = cursorProviderMark/);
    assert.match(widget, /provider === "cursor"\)\s+return isLight \? "icons\/cursor-dark\.svg" : "icons\/cursor-light\.svg"/);
    assert.match(pane, /objectName: "cursorRefresh"/);
    assert.match(pane, /command: \["opentracker", "fetch", "cursor"\]/);
    assert.match(widget, /item\.objectName = "cursorPane"/);
    assert.match(pane, /if \(timedOut \|\| awaitingExit\)[\s\S]*?awaitingExit = false;[\s\S]*?return;/);
    assert.match(pane, /if \(loading \|\| awaitingExit\)/);
    assert.match(pane, /function stopRequest\(message\)[\s\S]*?timedOut = true;[\s\S]*?awaitingExit = true;[\s\S]*?fetchProcess\.signal\(9\)/);
});

test("Cursor is grouped with provider tabs and utilities are outside the scroller", () => {
    const tabs = widget.slice(widget.indexOf("id: providerTabRow"), widget.indexOf("id: partialAccountsBanner"));
    const ids = [...tabs.matchAll(/"id": "([a-z]+)"/g)].map(match => match[1]);
    assert.deepEqual(ids.slice(-4), ["copilot", "kimi", "cursor", "antigravity"]);
    assert.ok(!ids.some(id => ["subscriptions", "history", "reminders"].includes(id)));
    const menu = widget.slice(widget.indexOf('objectName: "utilityMenu"'), widget.indexOf("function paneAvailableHeight"));
    assert.deepEqual([...menu.matchAll(/"id":\s*"([a-z]+)"/g)].map(match => match[1]), ["subscriptions", "history", "reminders"]);
});

test("Cursor usage accepts only reported monthly or plan windows and exact spend strings", () => {
    const safeUsage = vm.runInNewContext(`(${method("safeUsage")})`);
    const normalized = safeUsage({ experimental: true, plan: "Pro", spendUsd: "12.30", windows: [
        { id: "monthly", usedPercent: 38.5, resetsAt: "2026-10-01T00:00:00Z" },
        { id: "weekly", usedPercent: 10 },
        { id: "plan", usedPercent: 15 },
        { id: "monthly", usedPercent: "0" }
    ] });
    assert.deepEqual(JSON.parse(JSON.stringify(normalized)), {
        experimental: true, plan: "Pro", spendUsd: "12.30",
        windows: [{ id: "monthly", usedPercent: 38.5, resetsAt: "2026-10-01T00:00:00Z" }, { id: "plan", usedPercent: 15 }]
    });
    assert.equal(safeUsage({ experimental: false, windows: [{ id: "monthly", usedPercent: 0 }] }), null);
    assert.equal(safeUsage({ experimental: true, spendUsd: "NaN", windows: [] }).spendUsd, undefined);
    assert.match(pane, /Reported plan spend/);
    assert.match(pane, /Usage reported by Cursor is not available\./);
    assert.match(pane, /objectName: "cursorLoginHint"[\s\S]*?visible: !root\.safe[\s\S]*?cursor-agent login/);
    assert.match(pane, /text: modelData\.usedPercent \+ "% used"/);
    assert.match(pane, /Math\.max\(0, Math\.min\(100, modelData\.usedPercent\)\)/);
    const failureMessage = vm.runInNewContext(`(${method("failureMessage")})`);
    for (const phrase of ["cursor-agent auth file missing", "Cursor session expired", "signed-in session rejected", "not configured"]) {
        assert.match(failureMessage(phrase, true), /cursor-agent login/);
    }
    for (const phrase of ["unknown command", "unknown subcommand", "unknown provider"]) {
        assert.match(failureMessage(phrase, true), /newer OpenTracker CLI/);
    }
    assert.match(failureMessage("unrelated private stderr", true), /^Could not load Cursor usage/);
    assert.match(failureMessage("usage request timed out for Cursor", true), /^Cursor usage request timed out/);
    assert.match(failureMessage("", false), /^OpenTracker CLI could not start/);
    assert.doesNotMatch(pane, /text:.*errorBuffer|text:.*stderr/i);
});
