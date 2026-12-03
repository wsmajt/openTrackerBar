import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import test from "node:test";

const source = readFileSync(new URL("../ReminderTracker.qml", import.meta.url), "utf8");
function qmlFunction(name) {
    const start = source.indexOf(`function ${name}(`);
    assert.notEqual(start, -1, `missing ${name}`);
    const open = source.indexOf("{", start);
    let depth = 0;
    for (let i = open; i < source.length; i++) {
        if (source[i] === "{") depth++;
        if (source[i] === "}" && --depth === 0)
            return new Function("root", `return (${source.slice(start, i + 1)});`)(root);
    }
    throw new Error(`unterminated ${name}`);
}
const root = { maxObservationAgeMs: 900_000, maxUpcomingMs: 30 * 86400_000, maxEvents: 100, maxDecisions: 100 };
root.timestamp = qmlFunction("timestamp");
root.boundedWindow = qmlFunction("boundedWindow");
const decide = qmlFunction("decide");
const now = Date.parse("2026-12-03T12:00:00Z");
const base = { key: "session opaque", observedAt: "2026-12-03T11:59:00Z", verified: true, fresh: true };
const input = (events, more = {}) => ({ optIn: true, now, identityKey: "opaque/session:1", deliverPath: "reminders/session-1", seen: [], events, ...more });

test("returns upcoming reset with caller identity and delivery path", () => {
    const result = decide(input([{ ...base, resetAt: "2026-12-03T18:00:00Z" }]));
    assert.equal(result.length, 1);
    assert.equal(result[0].kind, "reset-upcoming");
    assert.equal(result[0].identityKey, "opaque/session:1");
    assert.equal(result[0].deliverPath, "reminders/session-1");
});

test("past reset requires fresh observation explicitly confirming it passed", () => {
    const event = { ...base, observedAt: "2026-12-03T12:01:00Z", resetAt: "2026-12-03T11:00:00Z", resetObserved: true };
    assert.equal(decide(input([event])).length, 0); // observation cannot come from the future
    event.observedAt = "2026-12-03T11:59:00Z";
    assert.equal(decide(input([event])).length, 1);
    assert.equal(decide(input([{ ...event, resetObserved: false }])).length, 0);
});

test("renewal and expiry require explicit confirmation, not token dates", () => {
    const event = { ...base, renewalAt: "2026-12-04T12:00:00Z", expiresAt: "2026-12-04T12:00:00Z" };
    assert.equal(decide(input([event])).length, 0);
    assert.deepEqual(decide(input([{ ...event, renewalConfirmed: true }])).map(item => item.kind), ["renewal-confirmed"]);
    assert.deepEqual(decide(input([{ ...event, expiryConfirmed: true }])).map(item => item.kind), ["expiry-confirmed"]);
});

test("rejects stale, unknown, malformed, and unverified observations", () => {
    const rows = [
        { ...base, resetAt: "2026-12-03T18:00:00Z", observedAt: "2026-12-03T10:00:00Z" },
        { ...base, resetAt: "unknown" },
        { ...base, resetAt: "2026-02-31T18:00:00Z" },
        { ...base, resetAt: "2026-12-03T18:00:00Z", verified: false },
        { ...base, resetAt: "2026-12-03T18:00:00Z", fresh: false },
    ];
    assert.equal(decide(input(rows)).length, 0);
});

test("deduplicates across events and persisted seen keys, and respects opt-in and identity", () => {
    const event = { ...base, resetAt: "2026-12-03T18:00:00Z" };
    const result = decide(input([event, event]));
    assert.equal(result.length, 1);
    assert.equal(decide(input([event], { seen: [result[0].key] })).length, 0);
    assert.equal(decide(input([event], { optIn: false })).length, 0);
    assert.equal(decide(input([event], { identityKey: "" })).length, 0);
    assert.equal(decide(input([event], { deliverPath: "" })).length, 0);
});

test("caps work and ignores dates outside the bounded upcoming window", () => {
    const event = { ...base, resetAt: "2027-01-20T12:00:00Z" };
    assert.equal(decide(input([event])).length, 0);
    assert.match(source, /maxEvents: 100/);
    assert.match(source, /maxDecisions: 100/);
});
