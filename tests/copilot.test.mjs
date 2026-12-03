import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import vm from "node:vm";
import test from "node:test";

const source = readFileSync(new URL("../CopilotPane.qml", import.meta.url), "utf8");
const icon = readFileSync(new URL("../icons/copilot.svg", import.meta.url), "utf8");
const fixtures = {
  empty: [{ provider: "copilot", usage: { timePeriod: { year: 2026, month: 12 }, usageItems: [] } }],
  usage: [{ provider: "copilot", usage: { timePeriod: { year: 2026, month: 11 }, usageItems: [{ product: "Copilot", sku: "premium_requests", model: "Claude Sonnet", unitType: "requests", grossQuantity: 12, discountQuantity: 2, netQuantity: 10 }] } }]
};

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
  const context = vm.createContext({ Array, Number, String, Error });
  const normalize = qmlFunction("normalize").replace(/^function normalize/, "normalize: function");
  const quantityLabel = qmlFunction("quantityLabel").replace(/^function quantityLabel/, "quantityLabel: function");
  return vm.runInContext(`({${normalize}, ${quantityLabel}})`, context);
}

test("accepts the documented legacy wrapper and keeps quantities as reported", () => {
  const pane = makePane();
  const usage = pane.normalize(fixtures.usage);
  assert.deepEqual(JSON.parse(JSON.stringify(usage.timePeriod)), { year: 2026, month: 11 });
  assert.equal(usage.usageItems[0].grossQuantity, 12);
  assert.equal(usage.usageItems[0].discountQuantity, 2);
  assert.equal(usage.usageItems[0].netQuantity, 10);
  assert.equal(usage.usageItems[0].unitType, "requests");
  assert.equal(pane.quantityLabel(usage.usageItems[0].netQuantity, usage.usageItems[0].unitType), "10.00 requests");
});

test("an empty usage list is valid, while malformed wrapper data is rejected", () => {
  const pane = makePane();
  assert.deepEqual(JSON.parse(JSON.stringify(pane.normalize(fixtures.empty).usageItems)), []);
  for (const data of [[], [{ provider: "copilot", usage: {} }], [{ provider: "copilot", usage: { timePeriod: { year: 2026, month: 13 }, usageItems: [] } }], [{ provider: "copilot", usage: { timePeriod: { year: 2026, month: 1 }, usageItems: [{ product: "Copilot", sku: "x", model: "x", unitType: "requests", grossQuantity: 1, discountQuantity: 0, netQuantity: -1 }] } }]])
    assert.throws(() => pane.normalize(data));
});

test("fetch is bounded and on demand, clears old data before refresh and on errors", () => {
  assert.match(source, /command: \["opentracker", "fetch", "copilot"\]/);
  assert.match(source, /timeoutMs: 30000/);
  assert.match(source, /maxOutputChars: 65536/);
  assert.match(source, /maxErrorChars: 4096/);
  assert.match(source, /if \(active && !attempted && !loading && !usage\)/);
  assert.match(source, /usage = null;\s*timedOut = false/);
  assert.match(source, /function fail\(message\) \{\s*loading = false;\s*usage = null;/);
  assert.match(source, /function stopRequest\(message\) \{\s*timedOut = true;\s*awaitingExit = true;\s*loading = false;\s*usage = null;/);
  assert.match(source, /objectName: "copilotEmpty"/);
  assert.match(source, /No Copilot usage was reported for this period/);
  assert.doesNotMatch(source, /quota|forecast|usedPercent|percentage|remaining/i);
});

test("the widget never receives a token and includes a local GitHub Copilot mark", () => {
  assert.match(source, /OPENTRACKER_COPILOT_TOKEN/);
  assert.match(source, /source: Qt\.resolvedUrl\("icons\/copilot\.svg"\)/);
  assert.match(source, /MultiEffect \{/);
  assert.match(source, /maskEnabled: true/);
  assert.match(source, /source: Rectangle \{[\s\S]*?color: Theme\.surfaceText/);
  assert.match(source, /maskSource: Image \{[\s\S]*?icons\/copilot\.svg[\s\S]*?visible: false[\s\S]*?layer\.enabled: true/);
  assert.doesNotMatch(source, /colorizationColor/);
  assert.match(icon, /<svg[\s\S]*<path/);
  assert.doesNotMatch(icon, /<script|(?:href|src)="https?:/i);
  assert.doesNotMatch(source, /\b(?:env|environment)\s*\[/i);
  assert.match(source, /property bool active/);
  assert.match(source, /property real availableHeight/);
  assert.match(source, /implicitHeight:/);
});
