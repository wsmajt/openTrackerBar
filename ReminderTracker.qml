import QtQml

QtObject {
    id: root

    // Pure decision engine. Callers own opt-in, persistence, and delivery.
    property int maxObservationAgeMs: 15 * 60 * 1000
    property int maxUpcomingMs: 30 * 24 * 60 * 60 * 1000
    property int maxEvents: 100
    property int maxDecisions: 100

    function timestamp(value) {
        if (typeof value !== "string" || value.length < 20 || value.length > 40 || !/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d{1,3})?Z$/.test(value))
            return NaN;

        var parsed = Date.parse(value);
        if (!Number.isFinite(parsed))
            return NaN;

        var date = new Date(parsed);
        var canonical = date.toISOString();
        // Reject normalized impossible dates such as February 31.
        var requested = value.slice(0, 19);
        return canonical.slice(0, 19) === requested ? parsed : NaN;
    }

    function boundedWindow(value, fallback) {
        return Number.isFinite(value) && value >= 0 ? Math.min(value, root.maxUpcomingMs) : fallback;
    }

    function decide(input) {
        function add(event, kind, when, observedAt) {
            var passedReset = kind === "reset-passed";
            if (!Number.isFinite(when) || (when < now && (!passedReset || now - when > root.maxUpcomingMs)) || (when >= now && when - now > leadMs))
                return ;

            var decisionKey = input.identityKey + "|" + event.key + "|" + kind + "|" + new Date(when).toISOString();
            if (seen[decisionKey] || emitted[decisionKey])
                return ;

            emitted[decisionKey] = true;
            output.push({
                "key": decisionKey,
                "identityKey": input.identityKey,
                "deliverPath": input.deliverPath,
                "eventKey": event.key,
                "kind": kind,
                "at": new Date(when).toISOString(),
                "observedAt": new Date(observedAt).toISOString()
            });
        }

        if (!input || typeof input !== "object" || Array.isArray(input) || input.optIn !== true || !Number.isFinite(input.now) || typeof input.identityKey !== "string" || !input.identityKey.trim() || typeof input.deliverPath !== "string" || !input.deliverPath.trim() || !Array.isArray(input.events) || !Array.isArray(input.seen))
            return [];

        var now = input.now;
        var leadMs = root.boundedWindow(input.upcomingLeadMs, 24 * 60 * 60 * 1000);
        var seen = Object.create(null);
        input.seen.slice(0, root.maxDecisions * 10).forEach(function(key) {
            if (typeof key === "string" && key.length <= 512)
                seen[key] = true;

        });
        var output = [];
        var emitted = Object.create(null);
        var events = input.events.slice(0, root.maxEvents);
        events.forEach(function(event) {
            if (output.length >= root.maxDecisions || !event || typeof event !== "object" || Array.isArray(event) || event.verified !== true || event.fresh !== true || typeof event.key !== "string" || !event.key.trim() || event.key.length > 256)
                return ;

            var observedAt = root.timestamp(event.observedAt);
            if (!Number.isFinite(observedAt) || observedAt > now || now - observedAt > root.maxObservationAgeMs)
                return ;

            var resetAt = root.timestamp(event.resetAt);
            if (Number.isFinite(resetAt)) {
                if (resetAt > now)
                    add(event, "reset-upcoming", resetAt, observedAt);
                else if (event.resetObserved === true && observedAt >= resetAt)
                    add(event, "reset-passed", resetAt, observedAt);
            }
            // Renewal and expiry dates are valid only when explicitly confirmed by a fresh source.
            if (event.renewalConfirmed === true) {
                var renewalAt = root.timestamp(event.renewalAt);
                if (Number.isFinite(renewalAt))
                    add(event, "renewal-confirmed", renewalAt, observedAt);

            }
            if (event.expiryConfirmed === true) {
                var expiryAt = root.timestamp(event.expiresAt);
                if (Number.isFinite(expiryAt))
                    add(event, "expiry-confirmed", expiryAt, observedAt);

            }
        });
        return output.slice(0, root.maxDecisions);
    }

}
