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

test("provider marks colorize white GPU sources and keep software fallback assets", () => {
    assert.match(widget, /layer\.effect: MultiEffect \{\s*colorization: 1\.0\s*colorizationColor: Theme\.surfaceText/);
    assert.match(widget, /layer\.enabled: GraphicsInfo\.api !== GraphicsInfo\.Software/);
    assert.doesNotMatch(widget, /providerLogoSvg|data:image\/svg\+xml/);
    const renderSource = widget.match(/function providerLogoRenderSource\(iconSource, graphicsApi\)\s*\{[\s\S]*?\n    \}/)?.[0];
    assert.ok(renderSource);
    const sourceFor = vm.runInNewContext(`(${renderSource})`, { GraphicsInfo: { Software: "Software" } });
    const providers = ["codex", "claude", "copilot", "deepseek", "kimi", "openrouter", "zai", "cursor", "antigravity"];
    for (const provider of providers) {
        const themeFallback = provider === "antigravity" ? "icons/antigravity-dark.svg" : `icons/${provider}-dark.svg`;
        const fallback = sourceFor(themeFallback, "Software");
        assert.equal(fallback, themeFallback);
        assert.ok(readFileSync(new URL(fallback, root), "utf8").includes("<svg"));
        const gpu = sourceFor(themeFallback, "OpenGL");
        assert.equal(gpu, provider === "antigravity" ? "icons/antigravity-light.svg" : `icons/${provider}-light.svg`);
        const svg = readFileSync(new URL(gpu, root), "utf8");
        assert.match(svg, /fill=["']#FFFFFF["']/i, `${gpu} lacks white glyph paint`);
    }
    const opencodeLight = "icons/opencode-go-light.svg";
    const opencodeDark = "icons/opencode-go-dark.svg";
    assert.equal(sourceFor(opencodeLight, "OpenGL"), opencodeLight);
    assert.equal(sourceFor(opencodeDark, "OpenGL"), opencodeDark);
    const opencode = readFileSync(new URL("icons/opencode-go-light.svg", root), "utf8");
    assert.match(opencode, /#CFCECD/);
    assert.match(opencode, /#211E1E/);
});

test("OpenCode marks render smaller inside the shared provider slot", () => {
    const mark = widget.match(/component ProviderMark: Item \{[\s\S]*?\n    \}/)?.[0];
    assert.ok(mark, "missing shared ProviderMark component");
    assert.match(mark, /width: markSize\s+height: markSize/);
    assert.match(mark, /anchors\.centerIn: parent/);
    assert.match(mark, /providerMark\.iconSource\.indexOf\("opencode-go-"\) !== -1/);
    assert.match(mark, /isOpenCodeMark \? 0\.8 : 1\.0/);
    assert.equal((mark.match(/isOpenCodeMark \? 0\.8 : 1\.0/g) ?? []).length, 2);
});
