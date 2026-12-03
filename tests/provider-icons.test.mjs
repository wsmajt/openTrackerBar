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
    const providers = new Set(["opencode-go", "opencode-zen", "codex", "claude", "openrouter", "zai", "deepseek"]);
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
