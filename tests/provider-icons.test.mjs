import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";
import vm from "node:vm";

const root = new URL("../", import.meta.url);
const widget = readFileSync(new URL("OpenTrackerBarWidget.qml", root), "utf8");

test("each provider selector resolves to a safe local SVG in both themes", () => {
    const resolver = widget.match(/function providerLogoPath\(provider\)\s*\{[\s\S]*?\n    \}/)?.[0];
    assert.ok(resolver, "missing provider logo resolver");
    const tabSection = widget.slice(widget.indexOf("id: providerTabs"), widget.indexOf("id: partialAccountsBanner"));
    assert.ok(tabSection.includes("providerLogoPath"));
    const providers = new Set(["opencode-go", "opencode-zen", "codex", "claude", "openrouter", "zai", "deepseek", "cursor"]);
    for (const match of tabSection.matchAll(/(?:"logo"\s*:\s*|providerLogoPath\()"([a-z0-9-]+)"/g)) providers.add(match[1]);

    for (const isLightMode of [true, false]) {
        const pathFor = vm.runInNewContext(`(${resolver})`, { SessionData: { isLightMode } });
        for (const provider of providers) {
            const path = pathFor(provider);
            assert.match(path, /^icons\/[a-z0-9-]+\.svg$/, `missing local icon for ${provider}`);
            const svg = readFileSync(new URL(path, root), "utf8");
            assert.match(svg, /<svg\b/i, `not an SVG: ${path}`);
            assert.doesNotMatch(svg, /<(?:script|foreignObject)\b|\bhref\s*=\s*["'](?:https?:|\/\/)|\bon[a-z]+\s*=/i);
        }
    }
});

test("provider marks follow custom theme ink without changing paths or masks", () => {
    const start = widget.indexOf("function providerLogoSvg(");
    const end = widget.indexOf("component ProviderMark:", start);
    assert.ok(start >= 0 && end > start);
    const recolor = vm.runInNewContext(`(${widget.slice(start, end).trim()})`);
    const foreground = "#aadaf0";
    const secondary = "#7989ab";
    const stripFill = svg => svg.replace(/\bfill=(['"])(.*?)\1/gi, "fill");
    for (const provider of ["opencode-go", "codex", "claude", "copilot", "deepseek", "kimi", "openrouter", "zai", "cursor"]) {
        for (const variant of ["light", "dark"]) {
            const original = readFileSync(new URL(`icons/${provider}-${variant}.svg`, root), "utf8");
            const result = recolor(original, foreground, secondary);
            assert.match(result, /#aadaf0/, `${provider} did not use the theme color`);
            assert.equal(stripFill(result), stripFill(original), `${provider} SVG geometry changed`);
            if (provider === "opencode-go") {
                assert.match(result, /#7989ab/);
                const mask = svg => svg.match(/<mask\b[\s\S]*?<\/mask>/)?.[0];
                assert.ok(mask(original));
                assert.equal(mask(result), mask(original));
            }
        }
    }
    assert.equal(recolor('<svg/>', 'invalid', secondary), '');
});
