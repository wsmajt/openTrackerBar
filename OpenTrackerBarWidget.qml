pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Effects
import Quickshell
import Quickshell.Io
import qs.Common
import qs.Services
import qs.Widgets
import qs.Modules.Plugins
import qs.DCommon.Widgets as DCommonWidgets

PluginComponent {
    id: root

    // === State ===
    property var providers: []
    property var opencodeProviders: []
    property var openaiProviders: []
    property var claudeProviders: []
    property string activeTab: "opencode"
    property bool isLoading: false
    property bool hasError: false
    property string errorMessage: ""
    property string opencodeError: ""
    property string openaiError: ""
    property string claudeError: ""
    property string lastUpdated: ""
    property string opencodeJsonBuffer: ""
    property string opencodeZenJsonBuffer: ""
    property string openaiJsonBuffer: ""
    property string claudeJsonBuffer: ""
    property int pendingFetches: 0
    property var providerTimes: ({
            "opencode-go": 0,
            "opencode-zen": 0,
            "codex": 0,
            "claude": 0
        })
    property var providerStale: ({})
    property var providerErrors: ({
            "opencode-go": "",
            "opencode-zen": "",
            "codex": "",
            "claude": ""
        })
    property var fetchActive: ({
            "opencode-go": false,
            "opencode-zen": false,
            "codex": false,
            "claude": false
        })
    property var fetchTimeouts: ({
            "opencode-go": "",
            "opencode-zen": "",
            "codex": "",
            "claude": ""
        })
    property var fetchAwaitingExit: ({
            "opencode-go": false,
            "opencode-zen": false,
            "codex": false,
            "claude": false
        })
    property var fetchStarted: ({
            "opencode-go": false,
            "opencode-zen": false,
            "codex": false,
            "claude": false
        })
    property var fetchStderr: ({
            "opencode-go": "",
            "opencode-zen": "",
            "codex": "",
            "claude": ""
        })
    property real clockNow: Date.now()
    onClockNowChanged: root.invalidateLocalStatsForDay()
    property int fetchTimeoutMs: 30000
    readonly property var barSources: root.normalizeBarSources(root.pluginData && root.pluginData.barSources !== undefined ? root.pluginData.barSources : root.legacyBarSources(root.pluginData ? root.pluginData.barProvider : undefined))
    readonly property string usageDisplayMode: root.pluginData && root.pluginData.usageDisplayMode === "remaining" ? "remaining" : "used"
    readonly property var barSourceWindows: root.normalizeBarSourceWindows(root.pluginData ? root.pluginData.barSourceWindows : null)
    readonly property bool notificationsEnabled: root.pluginData && root.pluginData.notificationsEnabled === true
    readonly property string emailMaskMode: root.pluginData && root.pluginData.emailMaskMode === "domain" ? "domain" : "prefix"
    readonly property string emailMaskFill: root.pluginData && root.pluginData.emailMaskFill === "•" ? "•" : "*"
    readonly property int emailMaskCount: root.pluginData && [1, 2, 3].indexOf(root.pluginData.emailMaskCount) !== -1 ? root.pluginData.emailMaskCount : 3
    readonly property bool showBarLabels: !root.pluginData || root.pluginData.showBarLabels !== false
    readonly property bool codexAggregateEnabled: root.pluginData && root.pluginData.codexAggregateEnabled === true
    readonly property real zenBalanceThreshold: {
        var value = root.pluginData ? root.validNumber(root.pluginData.zenBalanceThreshold) : null;
        return value !== null && value >= 0 ? value : 1;
    }
    property var alertQueue: []
    property bool alertProcessBusy: false
    property bool alertTimedOut: false
    property var alertActiveRecord: null
    property string alertOutput: ""
    property int alertTimeoutMs: 15000
    readonly property bool localStatsEnabled: root.pluginData && root.pluginData.localStatsEnabled === true
    property var localStats: null
    property bool localStatsLoading: false
    property string localStatsError: ""
    property string localStatsBuffer: ""
    property string localStatsStderr: ""
    property int localStatsTimeoutMs: 25000
    property real localStatsUpdatedAt: 0
    property bool localStatsAwaitingExit: false
    property bool localStatsStarted: false
    property bool subscriptionsExpanded: false
    property bool codexCompact: pluginData && pluginData.codexCompact === true
    property string codexAccountSort: pluginData && ["default", "headroom", "reset"].indexOf(pluginData.codexAccountSort) !== -1 ? pluginData.codexAccountSort : "default"
    property string accountAttentionFilter: pluginData && ["all", "fresh", "exhausted", "stale", "unknown"].indexOf(pluginData.accountAttentionFilter) !== -1 ? pluginData.accountAttentionFilter : "all"
    property string accountGroupFilter: "all"
    property string pendingAccountFocus: ""
    property bool openRouterExpanded: false
    property bool zaiExpanded: false
    property bool deepSeekExpanded: false
    property string extraView: ""
    property bool openRouterLoading: false
    property string openRouterStatus: ""
    property var openRouterUsage: null
    property string openRouterSourceId: ""
    property string openRouterObservedAt: ""
    property bool openRouterStale: false
    property string openRouterBuffer: ""
    property string openRouterStderr: ""
    property bool openRouterStarted: false
    property bool openRouterAwaitingExit: false
    property bool openRouterTimedOut: false
    property bool subscriptionsLoading: false
    property string subscriptionsStatus: ""
    property var subscriptionsRows: []
    property string subscriptionsBuffer: ""
    property real subscriptionsUpdatedAt: 0
    property bool subscriptionsSucceeded: false
    property bool subscriptionsStarted: false
    property bool subscriptionsAwaitingExit: false
    property bool subscriptionsTimedOut: false
    property string subscriptionsStderr: ""
    property int subscriptionsTimeoutMs: 35000

    // === Settings ===
    property int refreshIntervalMs: {
        var val = pluginData.refreshInterval;
        return val ? parseInt(val) : 120000;
    }

    function isResetArray(value) {
        return Array.isArray(value) || (value instanceof Array && Object.prototype.toString.call(value) === "[object V4Sequence]");
    }

    function resetCreditsOf(usage) {
        var resetCredits = usage && typeof usage === "object" && !root.isResetArray(usage) ? usage.resetCredits : null;
        if (!resetCredits || typeof resetCredits !== "object" || root.isResetArray(resetCredits))
            return {
                available: null,
                applicable: null
            };
        function validCount(value) {
            return typeof value === "number" && Number.isSafeInteger(value) && value >= 0 ? value : null;
        }
        var result = {
            available: validCount(resetCredits.available),
            applicable: validCount(resetCredits.applicable)
        };
        var creditSequence = resetCredits.credits;
        if (root.isResetArray(creditSequence)) {
            var credits = [];
            for (var i = 0; i < creditSequence.length; i++) {
                var credit = creditSequence[i];
                if (!credit || typeof credit !== "object" || root.isResetArray(credit))
                    continue;
                if (credit.expiresAt !== undefined && credit.expiresAt !== null && typeof credit.expiresAt !== "string")
                    continue;
                var normalizedCredit = {};
                if (credit.expiresAt !== undefined)
                    normalizedCredit.expiresAt = credit.expiresAt;
                credits.push(normalizedCredit);
            }
            result.credits = credits;
        }
        return result;
    }

    function resetExpiryInfo(credit) {
        function info(kind, label, urgent, epoch) {
            var result = {
                kind: kind,
                label: label,
                urgent: urgent
            };
            if (epoch !== undefined)
                result.epoch = epoch;
            return result;
        }
        if (!credit || typeof credit !== "object" || root.isResetArray(credit) || credit.expiresAt === undefined)
            return info("unknown", "Expiry unknown", false);
        if (credit.expiresAt === null)
            return info("never", "Never expires", false);
        if (typeof credit.expiresAt !== "string")
            return info("unknown", "Expiry unknown", false);
        var match = /^(\d\d\d\d)-(\d\d)-(\d\d)T(\d\d):(\d\d):(\d\d)(?:\.\d+)?(Z|[+-]\d\d:\d\d)$/.exec(credit.expiresAt);
        if (!match)
            return info("unknown", "Expiry unknown", false);
        var year = Number(match[1]), month = Number(match[2]), day = Number(match[3]);
        var hour = Number(match[4]), minute = Number(match[5]), second = Number(match[6]);
        var daysInMonth = [31, (year % 4 === 0 && (year % 100 !== 0 || year % 400 === 0)) ? 29 : 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31];
        if (month < 1 || month > 12 || day < 1 || day > daysInMonth[month - 1] || hour > 23 || minute > 59 || second > 59)
            return info("unknown", "Expiry unknown", false);
        if (match[7] !== "Z" && (Number(match[7].slice(1, 3)) > 23 || Number(match[7].slice(4, 6)) > 59))
            return info("unknown", "Expiry unknown", false);
        var epoch = Date.parse(credit.expiresAt);
        if (!Number.isFinite(epoch))
            return info("unknown", "Expiry unknown", false);
        var remaining = epoch - root.clockNow;
        if (remaining <= 0)
            return info("expired", "Expired", true, epoch);
        if (remaining <= 5 * 60 * 60 * 1000) {
            if (remaining < 60 * 1000)
                return info("dated", "Less than 1m", true, epoch);
            var totalMinutes = Math.floor(remaining / 60000);
            var hours = Math.floor(totalMinutes / 60), minutes = totalMinutes % 60;
            return info("dated", "Expires in " + (hours ? hours + "h " : "") + minutes + "m", true, epoch);
        }
        var futureMinutes = Math.floor(remaining / 60000);
        var futureHours = Math.floor(futureMinutes / 60), futureRemainder = futureMinutes % 60;
        if (futureHours >= 24)
            return info("dated", "Expires in " + Math.floor(futureHours / 24) + "d " + (futureHours % 24) + "h", false, epoch);
        return info("dated", "Expires in " + (futureHours ? futureHours + "h " : "") + futureRemainder + "m", false, epoch);
    }

    // === Derived: highest-usage provider for the bar pill ===
    readonly property var highestProvider: {
        if (providers.length === 0)
            return null;
        var filtered = providers.filter(function (p) {
            return p && p.usage && root.barUsageWindow(root.sourceIdOf(p), p.usage) && !p.error;
        });
        if (filtered.length === 0)
            return null;
        var highest = filtered[0];
        for (var i = 1; i < filtered.length; i++) {
            if (root.barUsageWindow(root.sourceIdOf(filtered[i]), filtered[i].usage).usedPercent > root.barUsageWindow(root.sourceIdOf(highest), highest.usage).usedPercent)
                highest = filtered[i];
        }
        return highest;
    }

    readonly property real highestPercent: {
        if (!highestProvider || !highestProvider.usage || !root.barUsageWindow(root.sourceIdOf(highestProvider), highestProvider.usage))
            return 0;
        return root.barUsageWindow(root.sourceIdOf(highestProvider), highestProvider.usage).usedPercent;
    }

    readonly property string highestName: {
        if (!highestProvider)
            return "N/A";
        return root.sourceName(highestProvider);
    }

    readonly property var barProviders: root.selectBarProviders(root.providers, root.barSources)
    readonly property var displayedBarProviders: root.displayBarProviders()

    function displayBarProviders() {
        if (!root.codexAggregateEnabled || !root.barSources.some(function (id) {
            return root.sourceKind(id) === "codex";
        }))
            return root.barProviders;
        var others = root.barProviders.filter(function (item) {
            return root.sourceKind(root.sourceIdOf(item)) !== "codex";
        });
        others.push({
            provider: "codex-aggregate",
            sourceId: "codex-aggregate",
            usage: {}
        });
        return others;
    }

    function normalizeBarSources(value) {
        var allowed = ["opencode-go", "opencode-zen", "codex", "claude"];
        if (!Array.isArray(value))
            return ["opencode-go", "opencode-zen", "codex"];
        var result = allowed.filter(function (id) {
            return value.indexOf(id) !== -1;
        });
        value.forEach(function (id) {
            if (root.validSourceId(id) && result.indexOf(id) === -1)
                result.push(id);
        });
        return result;
    }

    function legacyBarSources(value) {
        if (value === "opencode")
            return ["opencode-go", "opencode-zen"];
        if (value === "openai")
            return ["codex"];
        return ["opencode-go", "opencode-zen", "codex"];
    }

    function isBarSourceSelected(id) {
        return (["opencode-go", "opencode-zen", "codex", "claude"].indexOf(id) !== -1 || root.validSourceId(id)) && root.barSources.indexOf(id) !== -1;
    }

    function toggleBarSource(id) {
        var allowed = ["opencode-go", "opencode-zen", "codex", "claude"];
        if ((allowed.indexOf(id) === -1 && !root.validSourceId(id)) || !root.pluginService || !root.pluginId || typeof root.pluginService.savePluginData !== "function")
            return false;
        var next;
        if (root.isBarSourceSelected(id))
            next = root.barSources.filter(function (source) {
                return source !== id;
            });
        else
            next = root.normalizeBarSources(root.barSources.concat([id]));
        try {
            return root.pluginService.savePluginData(root.pluginId, "barSources", next) !== false;
        } catch (error) {
            return false;
        }
    }

    function savePluginSetting(key, value) {
        if (!root.pluginService || !root.pluginId || typeof root.pluginService.savePluginData !== "function")
            return false;
        try {
            return root.pluginService.savePluginData(root.pluginId, key, value) !== false;
        } catch (error) {
            return false;
        }
    }

    function normalizeBarSourceWindows(value) {
        var result = ({
                "opencode-go": "rolling",
                "codex": "primary",
                "opencode-zen": "none",
                "claude": "fiveHour"
            });
        if (!value || typeof value !== "object" || Array.isArray(value))
            return result;
        if (["rolling", "weekly", "monthly"].indexOf(value["opencode-go"]) !== -1)
            result["opencode-go"] = value["opencode-go"];
        if (["primary", "secondary"].indexOf(value.codex) !== -1)
            result.codex = value.codex;
        if (value["opencode-zen"] === "none")
            result["opencode-zen"] = "none";
        if (["fiveHour", "sevenDay", "sonnet", "opus"].indexOf(value.claude) !== -1)
            result.claude = value.claude;
        Object.keys(value).forEach(function (id) {
            var kind = root.sourceKind(id);
            var valid = kind === "codex" ? ["primary", "secondary"] : kind === "claude" ? ["fiveHour", "sevenDay", "sonnet", "opus"] : [];
            if (root.validSourceId(id) && valid.indexOf(value[id]) !== -1)
                result[id] = value[id];
        });
        return result;
    }

    function validSourceId(id) {
        return typeof id === "string" && /^cliproxyapi:(codex|claude):[A-Za-z0-9._-]+$/.test(id);
    }
    function sourceIdOf(item) {
        return item && typeof item.sourceId === "string" && item.sourceId ? item.sourceId : item ? item.provider : "";
    }
    function sourceKind(id) {
        return typeof id === "string" && id.indexOf("cliproxyapi:") === 0 ? id.split(":")[1] : id;
    }
    function maskAccountEmail(value, mode, fill, count) {
        var parts = root.emailParts(value);
        return parts ? root.maskEmailParts(parts, mode, fill, count) : "";
    }
    function emailParts(value) {
        if (typeof value !== "string" || /[\s\u0000-\u001f\u007f]/.test(value))
            return null;
        var at = value.indexOf("@");
        if (at <= 0 || at !== value.lastIndexOf("@") || at === value.length - 1)
            return null;
        var local = Array.from(value.slice(0, at)), domain = Array.from(value.slice(at + 1));
        var domainText = domain.join("");
        if (!local.length || !domain.length || ["/", "\\", ":", "?", "#", "[", "]", "@", "%", "=", "<", ">", "\"", "'", ",", ";", "(", ")", "_"].some(function (character) {
            return domainText.indexOf(character) !== -1;
        }) || domain[0] === "." || domain[domain.length - 1] === "." || domainText.indexOf("..") !== -1)
            return null;
        return {
            prefix: local.slice(0, Math.min(2, local.length - 1)).join(""),
            domain: domain.join("")
        };
    }
    function maskEmailParts(parts, mode, fill, count) {
        if (!parts || typeof parts.prefix !== "string" || typeof parts.domain !== "string")
            return "";
        mode = mode === undefined ? root.emailMaskMode : mode;
        fill = fill === undefined ? root.emailMaskFill : fill;
        count = count === undefined ? root.emailMaskCount : count;
        if (mode !== "prefix" && mode !== "domain")
            mode = "prefix";
        if (fill !== "*" && fill !== "•")
            fill = "*";
        if ([1, 2, 3].indexOf(count) === -1)
            count = 3;
        var mask = fill.repeat(count);
        return mode === "domain" ? mask + "@" + parts.domain : parts.prefix + mask + "@" + Array.from(parts.domain).slice(0, 2).join("") + mask;
    }
    function safeUsage(value) {
        var result = {};
        Object.keys(value || {}).forEach(function (key) {
            if (key !== "accountEmail" && key !== "accountId" && key !== "authIndex" && key !== "resetTarget")
                result[key] = value[key];
        });
        return result;
    }
    function sourceName(item) {
        if (!item)
            return "";
        var savedAlias = root.accountAlias(root.sourceIdOf(item));
        if (savedAlias)
            return root.formatProviderName(root.sourceKind(root.sourceIdOf(item))) + " · " + savedAlias;
        var kind = root.sourceKind(root.sourceIdOf(item));
        var label = item.sourceEmailParts ? root.maskEmailParts(item.sourceEmailParts) : item.accountLabel;
        if (label) {
            var peersWithLabel = root.providers.filter(function (entry) {
                return entry && entry.provider === kind && (entry.sourceEmailParts ? root.maskEmailParts(entry.sourceEmailParts) : entry.accountLabel) === label;
            }).slice().sort(function (a, b) {
                return root.sourceIdOf(a) < root.sourceIdOf(b) ? -1 : 1;
            });
            var labelIndex = peersWithLabel.findIndex(function (entry) {
                return root.sourceIdOf(entry) === root.sourceIdOf(item);
            });
            return root.formatProviderName(kind) + " · " + label + (peersWithLabel.length > 1 ? " · " + (labelIndex + 1) : "");
        }
        if (item.origin !== "cliproxyapi")
            return root.formatProviderName(item.provider);
        var id = root.sourceIdOf(item), kind = root.sourceKind(id), peers = root.providers.filter(function (entry) {
            return entry && entry.origin === "cliproxyapi" && root.sourceKind(root.sourceIdOf(entry)) === kind;
        }).slice().sort(function (a, b) {
            return root.sourceIdOf(a) < root.sourceIdOf(b) ? -1 : 1;
        });
        return root.formatProviderName(kind) + " · Proxy " + (peers.findIndex(function (entry) {
                return root.sourceIdOf(entry) === id;
            }) + 1);
    }
    function accountAlias(sourceId) {
        var aliases = root.pluginData && root.pluginData.accountAliases;
        var item = root.providers.find(function (entry) {
            return root.sourceIdOf(entry) === sourceId;
        });
        return root.aliasEligible(item) && aliases && typeof aliases === "object" ? root.sanitizeAccountAlias(aliases[sourceId]) : "";
    }
    function aliasEligible(item) {
        return !!item && item.provider === "codex" && item.origin === "cliproxyapi" && item.aliasEligible === true && root.validSourceId(root.sourceIdOf(item));
    }
    function sanitizeAccountAlias(value) {
        if (typeof value !== "string" || /[\u0000-\u001f\u007f<>]/.test(value))
            return "";
        var alias = value.trim();
        if (!alias || alias.length > 40 || /\S+@\S+/.test(alias) || /^(?:sk-|sess-|eyJ)/i.test(alias) || /^[A-Za-z0-9+/_=-]{40,}$/.test(alias))
            return "";
        return alias;
    }
    function saveAccountAlias(sourceId, value) {
        var item = root.providers.find(function (entry) {
            return root.sourceIdOf(entry) === sourceId;
        });
        if (!root.aliasEligible(item) || typeof value !== "string")
            return false;
        var alias = root.sanitizeAccountAlias(value);
        if (value.trim() && !alias)
            return false;
        var next = Object.assign({}, root.pluginData && root.pluginData.accountAliases || {});
        if (alias && root.providers.some(function (entry) {
            return root.sourceIdOf(entry) !== sourceId && root.aliasEligible(entry) && root.accountAlias(root.sourceIdOf(entry)).toLowerCase() === alias.toLowerCase();
        }))
            return false;
        if (alias)
            next[sourceId] = alias;
        else
            delete next[sourceId];
        return root.savePluginSetting("accountAliases", next);
    }
    function sourceFetching(id) {
        return !!root.fetchActive[root.sourceKind(id)];
    }
    function sourceUpdatedLabel(id) {
        return root.providerUpdatedLabel(id);
    }
    function sourceIsStale(id) {
        return root.providerIsStale(id);
    }
    function sourceError(id) {
        var kind = root.sourceKind(id);
        var category = root.providerErrors[kind] || "";
        if (category === "partial")
            return root.providerStale && root.providerStale[id] ? root.providerError(kind) : "";
        return root.providerError(kind);
    }
    function sourceHint(id) {
        return root.providerHint(root.sourceKind(id));
    }
    function sourceRecoveryCommand(id) {
        return root.providerRecoveryCommand(root.sourceKind(id));
    }
    function availableSourceWindows(item) {
        return root.availableBarWindows(root.sourceKind(root.sourceIdOf(item)), item ? item.usage : null);
    }
    function selectedSourceWindowKey(item) {
        return root.selectedWindowKey(root.sourceIdOf(item));
    }
    function setSourceWindow(item, key) {
        return item ? root.setBarSourceWindow(root.sourceIdOf(item), key) : false;
    }
    function sourceUsageWindow(item) {
        return item ? root.barUsageWindow(root.sourceIdOf(item), item.usage) : null;
    }
    function sourceWindowLabel(item) {
        return item ? root.barWindowLabel(root.sourceIdOf(item), item.usage) : "";
    }

    function selectedWindowKey(provider) {
        if (root.validSourceId(provider))
            return root.barSourceWindows[provider] || (root.sourceKind(provider) === "claude" ? "fiveHour" : "primary");
        return provider === "opencode-go" ? root.barSourceWindows[provider] || "rolling" : provider === "codex" ? root.barSourceWindows[provider] || "primary" : provider === "claude" ? root.barSourceWindows[provider] || "fiveHour" : "none";
    }

    function availableBarWindows(provider, usage) {
        provider = root.sourceKind(provider);
        var candidates = provider === "opencode-go" ? [["rolling", "Rolling", root.primaryUsage(usage)], ["weekly", "Weekly", root.secondaryUsage(usage)], ["monthly", "Monthly", root.tertiaryUsage(usage)]] : provider === "codex" ? [["primary", "Session", root.primaryUsage(usage)], ["secondary", "Weekly", root.secondaryUsage(usage)]] : provider === "claude" ? [["fiveHour", "5-hour", root.claudeUsageWindow(usage, "fiveHour")], ["sevenDay", "Weekly", root.claudeUsageWindow(usage, "sevenDay")], ["sonnet", "Sonnet", root.claudeUsageWindow(usage, "sonnet")], ["opus", "Opus", root.claudeUsageWindow(usage, "opus")]] : [];
        return candidates.filter(function (entry) {
            return root.validUsageWindow(entry[2]);
        }).map(function (entry) {
            return {
                key: entry[0],
                label: entry[1]
            };
        });
    }

    function barUsageWindow(provider, usage) {
        var sourceId = provider;
        var kind = root.sourceKind(sourceId);
        var windows = root.availableBarWindows(kind, usage);
        if (!windows.length)
            return null;
        var key = root.selectedWindowKey(sourceId);
        var actual = windows.find(function (entry) {
            return entry.key === key;
        }) || windows[0];
        if (kind === "claude")
            return root.claudeUsageWindow(usage, actual.key);
        return actual.key === "rolling" || actual.key === "primary" ? root.primaryUsage(usage) : actual.key === "weekly" || actual.key === "secondary" ? root.secondaryUsage(usage) : root.tertiaryUsage(usage);
    }

    function barWindowLabel(provider, usage) {
        var sourceId = provider;
        var kind = root.sourceKind(sourceId);
        var windows = root.availableBarWindows(kind, usage);
        if (!windows.length)
            return "";
        var key = root.selectedWindowKey(sourceId);
        return (windows.find(function (entry) {
                return entry.key === key;
            }) || windows[0]).label;
    }

    function setBarSourceWindow(provider, key) {
        var kind = root.sourceKind(provider);
        if (kind !== "opencode-go" && kind !== "codex" && kind !== "claude")
            return false;
        if (root.validSourceId(provider) && root.barSourceWindows[provider] === key)
            return true;
        var item = root.providers.find(function (entry) {
            return root.sourceIdOf(entry) === provider;
        });
        if (!item || !root.availableBarWindows(kind, item.usage).some(function (entry) {
            return entry.key === key;
        }))
            return false;
        var next = Object.assign({}, root.barSourceWindows);
        next[provider] = key;
        return root.savePluginSetting("barSourceWindows", next);
    }

    function setLocalStatsEnabled(enabled) {
        return typeof enabled === "boolean" && root.savePluginSetting("localStatsEnabled", enabled);
    }

    function setUsageDisplayMode(mode) {
        return (mode === "used" || mode === "remaining") && root.savePluginSetting("usageDisplayMode", mode);
    }

    function setNotificationsEnabled(enabled) {
        return typeof enabled === "boolean" && root.savePluginSetting("notificationsEnabled", enabled);
    }

    function setEmailMaskMode(mode) {
        return (mode === "prefix" || mode === "domain") && root.savePluginSetting("emailMaskMode", mode);
    }

    function setEmailMaskFill(fill) {
        return (fill === "*" || fill === "•") && root.savePluginSetting("emailMaskFill", fill);
    }

    function setEmailMaskCount(count) {
        return typeof count === "number" && [1, 2, 3].indexOf(count) !== -1 && root.savePluginSetting("emailMaskCount", count);
    }

    function setShowBarLabels(enabled) {
        return typeof enabled === "boolean" && root.savePluginSetting("showBarLabels", enabled);
    }
    function setCodexAggregateEnabled(enabled) {
        return typeof enabled === "boolean" && root.savePluginSetting("codexAggregateEnabled", enabled);
    }
    function codexAggregateSummary() {
        var ready = 0, exhausted = 0, stale = 0, unknown = 0;
        root.openaiProviders.filter(function (item) {
            return item && root.sourceKind(root.sourceIdOf(item)) === "codex";
        }).forEach(function (item) {
            var id = root.sourceIdOf(item), primary = root.primaryUsage(item.usage), weekly = root.secondaryUsage(item.usage);
            if (root.sourceIsStale(id)) {
                stale++;
                return;
            }
            if (!root.providerUpdatedAt(id)) {
                unknown++;
                return;
            }
            if (!primary || !weekly) {
                unknown++;
                return;
            }
            if (Number(primary.usedPercent) >= 100 || Number(weekly.usedPercent) >= 100)
                exhausted++;
            else
                ready++;
        });
        return {
            ready: ready,
            exhausted: exhausted,
            stale: stale,
            unknown: unknown
        };
    }
    function codexAggregateText() {
        var counts = root.codexAggregateSummary();
        var total = root.openaiProviders.filter(function (item) {
            return item && root.sourceKind(root.sourceIdOf(item)) === "codex";
        }).length;
        return counts.ready + "/" + total + " ready" + (counts.unknown ? " · " + counts.unknown + " unknown" : "");
    }
    function codexAggregateTooltip() {
        var counts = root.codexAggregateSummary();
        return "Codex accounts: " + counts.ready + " ready, " + counts.exhausted + " exhausted, " + counts.stale + " stale, " + counts.unknown + " unknown. Counts usage only. This does not switch accounts automatically.";
    }

    function subscriptionSemantics(row) {
        if (!row || typeof row !== "object")
            return {
                dateLabel: "Period ends",
                renewalLabel: "Renewal unconfirmed"
            };
        if (row.source === "live" && typeof row.willRenew === "boolean")
            return row.willRenew ? {
                dateLabel: "Planned renewal",
                renewalLabel: ""
            } : {
                dateLabel: "Access until",
                renewalLabel: "Does not auto-renew"
            };
        return {
            dateLabel: "Period ends",
            renewalLabel: "Renewal unconfirmed"
        };
    }

    function normalizeSubscriptions(data) {
        if (!Array.isArray(data))
            throw new Error("Expected a list");
        var rows = data.filter(function (row) {
            return row && typeof row === "object" && !Array.isArray(row) && typeof row.accountId === "string" && typeof row.activeUntil === "string" && Number.isFinite(Date.parse(row.activeUntil)) && (row.source === "live" || row.source === "token");
        }).map(function (row) {
            return {
                plan: typeof row.plan === "string" ? row.plan : "",
                activeUntil: row.activeUntil,
                willRenew: typeof row.willRenew === "boolean" ? row.willRenew : null,
                source: row.source,
                billingPeriod: typeof row.billingPeriod === "string" ? row.billingPeriod : ""
            };
        });
        if (data.length && !rows.length)
            throw new Error("No valid rows");
        return rows;
    }

    function subscriptionsDate(value) {
        if (typeof value !== "string" || !/^\d{4}-\d{2}-\d{2}T/.test(value) || !Number.isFinite(Date.parse(value)))
            return "";
        return Qt.formatDateTime(new Date(value), "d MMM yyyy");
    }

    function subscriptionTitle(row, index) {
        var title = row.plan || "Codex subscription " + (index + 1);
        if (!row.plan)
            return title;
        var matches = root.subscriptionsRows.filter(function (candidate) {
            return candidate.plan === row.plan;
        });
        return matches.length > 1 ? title + " " + (index + 1) : title;
    }

    function subscriptionExitIsStale(timedOut, awaitingExit) {
        return timedOut === true || awaitingExit === true;
    }

    function openSubscriptions() {
        root.subscriptionsExpanded = !root.subscriptionsExpanded;
        if (!root.subscriptionsExpanded)
            return;
        if (root.subscriptionsAwaitingExit) {
            root.subscriptionsStatus = "Previous lookup is still stopping. Try again shortly.";
            return;
        }
        if (root.subscriptionsLoading || (root.subscriptionsSucceeded && Date.now() - root.subscriptionsUpdatedAt < 15 * 60 * 1000))
            return;
        root.subscriptionsRows = [];
        root.subscriptionsStatus = "Loading subscriptions…";
        root.subscriptionsBuffer = "";
        root.subscriptionsStderr = "";
        root.subscriptionsStarted = false;
        root.subscriptionsAwaitingExit = false;
        root.subscriptionsTimedOut = false;
        root.subscriptionsLoading = true;
        procSubscriptions.running = true;
        if (procSubscriptions.running)
            subscriptionsWatchdog.restart();
        else
            root.subscriptionsFailure("OpenTracker CLI could not start. Install or update it, then try again.");
    }

    function subscriptionsFailure(message) {
        root.subscriptionsLoading = false;
        root.subscriptionsRows = [];
        root.subscriptionsStatus = message;
        root.subscriptionsUpdatedAt = 0;
        root.subscriptionsSucceeded = false;
        subscriptionsWatchdog.stop();
    }

    function finishSubscriptions(exitCode) {
        if (root.subscriptionsTimedOut)
            return;
        subscriptionsWatchdog.stop();
        root.subscriptionsLoading = false;
        if (exitCode !== 0) {
            var oldCommand = /unknown command.*subscriptions|unknown subcommand.*subscriptions|unknown flag.*subscriptions/i.test(root.subscriptionsStderr);
            root.subscriptionsFailure(!root.subscriptionsStarted || oldCommand ? "Subscriptions need a newer OpenTracker CLI. Update it, then try again." : "Could not load subscriptions. Try again.");
            return;
        }
        try {
            var rows = root.normalizeSubscriptions(JSON.parse(root.subscriptionsBuffer));
            root.subscriptionsRows = rows;
            var partialWarning = /^Warning: some Codex subscription data is unavailable\./m.test(root.subscriptionsStderr);
            root.subscriptionsStatus = partialWarning ? "Some subscription data is unavailable." : rows.length ? "" : "No subscriptions found.";
            root.subscriptionsUpdatedAt = Date.now();
            root.subscriptionsSucceeded = true;
        } catch (error) {
            root.subscriptionsFailure("OpenTracker returned subscription data this view cannot read. Update it, then try again.");
        }
    }

    function setZenBalanceThreshold(value) {
        var parsed = root.validNumber(value);
        if (typeof value === "boolean" || parsed === null || parsed < 0 || Math.abs(parsed * 100 - Math.round(parsed * 100)) > 1e-8)
            return false;
        return root.savePluginSetting("zenBalanceThreshold", Math.round(parsed * 100) / 100);
    }

    function displayPercent(window) {
        if (!root.validUsageWindow(window))
            return 0;
        var used = Math.max(0, Math.min(100, Number(window.usedPercent)));
        return root.usageDisplayMode === "remaining" ? 100 - used : used;
    }

    function selectBarProviders(sourceProviders, selectedSources) {
        var list = [];
        var selected = root.normalizeBarSources(selectedSources);
        selected.forEach(function (id) {
            var provider = sourceProviders.find(function (p) {
                return p && root.sourceIdOf(p) === id && !p.error && (root.barUsageWindow(id, p.usage) || (id === "opencode-zen" && root.hasZenBalance(p.usage)));
            });
            if (provider)
                list.push(provider);
        });
        return list;
    }

    readonly property var barHighestProvider: {
        if (root.barProviders.length === 0)
            return null;
        var quotaProviders = root.barProviders.filter(function (p) {
            return root.barUsageWindow(root.sourceIdOf(p), p.usage);
        });
        if (quotaProviders.length === 0)
            return null;
        var highest = quotaProviders[0];
        for (var i = 1; i < quotaProviders.length; i++) {
            if (root.barUsageWindow(root.sourceIdOf(quotaProviders[i]), quotaProviders[i].usage).usedPercent > root.barUsageWindow(root.sourceIdOf(highest), highest.usage).usedPercent)
                highest = quotaProviders[i];
        }
        return highest;
    }

    readonly property real barHighestPercent: {
        if (!root.barHighestProvider || !root.barHighestProvider.usage || !root.barUsageWindow(root.sourceIdOf(root.barHighestProvider), root.barHighestProvider.usage))
            return 0;
        return root.barUsageWindow(root.sourceIdOf(root.barHighestProvider), root.barHighestProvider.usage).usedPercent;
    }

    // === Helpers ===
    function findContainingPill(item) {
        var current = item;
        while (current) {
            if ("isMouseHovered" in current && "visualContent" in current && "contentItem" in current)
                return current;
            current = current.parent;
        }
        return null;
    }

    function getUsageColor(pct) {
        if (pct >= 80)
            return Theme.error;
        if (pct >= 60)
            return Theme.warning;
        return Theme.success;
    }

    function capitalizeFirst(s) {
        if (!s)
            return "";
        return s.charAt(0).toUpperCase() + s.slice(1);
    }

    function formatProviderName(name) {
        if (name === "opencode-go")
            return "Opencode Go";
        if (name === "opencode-zen")
            return "Opencode Zen";
        if (name === "codex")
            return "Codex";
        if (name === "claude")
            return "Claude";
        return capitalizeFirst(name);
    }

    function providerLogoPath(provider) {
        var isLight = !!SessionData.isLightMode;
        if (provider === "codex-aggregate")
            provider = "codex";
        if (provider === "opencode" || provider === "opencode-go" || provider === "opencode-zen") {
            return isLight ? "icons/opencode-go-dark.svg" : "icons/opencode-go-light.svg";
        }
        if (provider === "openai" || provider === "codex") {
            return isLight ? "icons/codex-dark.svg" : "icons/codex-light.svg";
        }
        if (provider === "claude")
            return isLight ? "icons/claude-dark.svg" : "icons/claude-light.svg";
        if (provider === "copilot")
            return isLight ? "icons/copilot-dark.svg" : "icons/copilot-light.svg";
        if (provider === "kimi")
            return isLight ? "icons/kimi-dark.svg" : "icons/kimi-light.svg";
        if (provider === "openrouter")
            return isLight ? "icons/openrouter-dark.svg" : "icons/openrouter-light.svg";
        if (provider === "zai")
            return isLight ? "icons/zai-dark.svg" : "icons/zai-light.svg";
        if (provider === "deepseek")
            return isLight ? "icons/deepseek-dark.svg" : "icons/deepseek-light.svg";
        if (provider === "cursor")
            return isLight ? "icons/cursor-dark.svg" : "icons/cursor-light.svg";
        if (provider === "antigravity")
            return "icons/antigravity.svg";
        return "";
    }

    function providerLogoSvg(svg, foreground, secondary) {
        if (typeof svg !== "string" || !svg.includes("<svg") || !/^#[0-9a-f]{6}$/i.test(foreground) || !/^#[0-9a-f]{6}$/i.test(secondary))
            return "";
        // Change only known paint attributes. Keep the SVG paths, clipping and
        // white luminance masks intact; no effect layer or raster recoloring.
        return svg.replace(/\bfill=(['"])(#202124|#fff(?:fff)?|black|#4b4646|#cfcecd|#f1ecec|#211e1e|#26251e|#edecec)\1/gi, function (match, quote, paint) {
            var accent = /^(#4b4646|#cfcecd)$/i.test(paint);
            return "fill=" + quote + (accent ? secondary : foreground) + quote;
        });
    }

    component ProviderMark: Item {
        id: providerMark
        required property string iconSource
        property real markSize: Theme.iconSizeSmall
        width: markSize
        height: markSize
        property string svgText: ""
        onIconSourceChanged: svgText = ""
        FileView {
            id: svgFile
            path: providerMark.iconSource === "" ? "" : Qt.resolvedUrl(providerMark.iconSource)
            blockWrites: true
            onLoaded: providerMark.svgText = text()
            onLoadFailed: providerMark.svgText = ""
        }
        Image {
            anchors.fill: parent
            source: {
                var svg = root.providerLogoSvg(providerMark.svgText, Theme.surfaceText.toString(), Theme.surfaceVariantText.toString());
                return svg === "" ? providerMark.iconSource : "data:image/svg+xml," + encodeURIComponent(svg);
            }
            sourceSize.width: providerMark.width
            sourceSize.height: providerMark.height
            fillMode: Image.PreserveAspectFit
            smooth: true
        }
    }

    Component {
        id: openRouterProviderMark
        ProviderMark {
            iconSource: root.providerLogoPath("openrouter")
        }
    }
    Component {
        id: zaiProviderMark
        ProviderMark {
            iconSource: root.providerLogoPath("zai")
        }
    }
    Component {
        id: deepSeekProviderMark
        ProviderMark {
            iconSource: root.providerLogoPath("deepseek")
        }
    }
    Component {
        id: copilotProviderMark
        ProviderMark {
            iconSource: root.providerLogoPath("copilot")
        }
    }
    Component {
        id: kimiProviderMark
        ProviderMark {
            iconSource: root.providerLogoPath("kimi")
        }
    }
    Component {
        id: cursorProviderMark
        ProviderMark {
            iconSource: root.providerLogoPath("cursor")
        }
    }
    Component {
        id: antigravityProviderMark
        ProviderMark {
            iconSource: root.providerLogoPath("antigravity")
        }
    }

    readonly property bool standaloneViewActive: root.openRouterExpanded || root.zaiExpanded || root.deepSeekExpanded || root.extraView !== ""

    function selectExtraView(view) {
        if (["copilot", "kimi", "subscriptions", "reminders", "history", "cursor", "antigravity"].indexOf(view) === -1)
            return false;
        root.openRouterExpanded = false;
        root.zaiExpanded = false;
        root.deepSeekExpanded = false;
        root.extraView = root.extraView === view ? "" : view;
        return true;
    }

    function selectLegacyView(view) {
        root.extraView = "";
        root.openRouterExpanded = view === "openrouter" ? !root.openRouterExpanded : false;
        root.zaiExpanded = view === "zai" ? !root.zaiExpanded : false;
        root.deepSeekExpanded = view === "deepseek" ? !root.deepSeekExpanded : false;
        if (view === "openrouter" && root.openRouterExpanded && !root.openRouterUsage && !root.openRouterLoading && !root.openRouterStatus)
            root.fetchOpenRouter();
    }

    function providerTab(provider) {
        return provider === "codex" || provider === "openai" ? "openai" : provider === "claude" ? "claude" : "opencode";
    }

    function currentProviders() {
        return activeTab === "openai" ? openaiProviders : activeTab === "claude" ? claudeProviders : opencodeProviders;
    }

    function currentError() {
        if (activeTab === "openai")
            return root.providerError("codex");
        if (activeTab === "claude")
            return root.providerError("claude");
        return [root.providerError("opencode-go"), root.providerError("opencode-zen")].filter(function (s) {
            return s !== "";
        }).join(" · ");
    }

    function providerError(id) {
        var category = providerErrors[id] || "";
        return ({
                "partial": "Some accounts could not be refreshed",
                "missing-cli": "OpenTracker CLI is not installed",
                "not-configured": "Provider is not configured",
                "auth-expired": "Sign-in has expired",
                "rate-limited": "Provider is rate limited",
                "http-error": "Provider request failed",
                "timeout": "Provider request timed out",
                "invalid-output": "Provider returned invalid data",
                "empty-output": "Provider returned no data",
                "unknown": "Provider request failed"
            })[category] || "";
    }

    function providerHint(id) {
        var category = root.providerErrors[id] || "";
        return ({
                "missing-cli": "Install opentracker-cli and refresh PATH before retrying.",
                "not-configured": "Sign in to this provider to continue.",
                "auth-expired": "Sign in again to refresh provider access.",
                "rate-limited": "Wait a while, then retry.",
                "http-error": "Check your network connection, then retry.",
                "timeout": "Retry this provider.",
                "invalid-output": "Update opentracker, then retry this provider.",
                "empty-output": "Update opentracker, then retry this provider.",
                "unknown": "Retry this provider using the command shown in the terminal."
            })[category] || "Retry this provider using the command shown in the terminal.";
    }

    function providerRecoveryCommand(id) {
        var category = root.providerErrors[id] || "";
        if (["opencode-go", "opencode-zen", "codex", "claude"].indexOf(id) === -1)
            return "opentracker version";
        if (category === "missing-cli")
            return "opentracker version";
        if (category === "auth-expired" || category === "not-configured")
            return id === "codex" ? "opentracker login codex" : id === "claude" ? "opentracker login claude" : "opentracker login opencode";
        return "opentracker fetch " + id + " --force";
    }

    function classifyProviderFailure(id, stderr, exitCode, started, reason) {
        if (!started)
            return "missing-cli";
        if (reason)
            return reason.indexOf("Timed out") >= 0 ? "timeout" : "unknown";
        var text = String(stderr || "").slice(0, 4096).toLowerCase();
        if (/not configured|not logged in|no credentials/.test(text))
            return "not-configured";
        if (/unauthorized|forbidden|authentication|token expired|login required|\b(?:http\s*)?40[13]\b/.test(text))
            return "auth-expired";
        if (/rate.?limit|too many requests|\b(?:http\s*)?429\b/.test(text))
            return "rate-limited";
        if (/\bhttp\s*[45]\d\d\b|request failed/.test(text))
            return "http-error";
        return exitCode === 0 ? "empty-output" : "unknown";
    }

    function providerUpdatedAt(id) {
        return Number(providerTimes[id]) || 0;
    }

    function providerIsStale(id) {
        if (root.providerStale && root.providerStale[id])
            return true;
        var updated = root.providerUpdatedAt(id);
        return updated > 0 && root.clockNow - updated >= root.refreshIntervalMs * 2;
    }

    function providerUpdatedLabel(id) {
        var updated = root.providerUpdatedAt(id);
        if (!updated)
            return "";
        var ageSeconds = Math.max(0, Math.floor((root.clockNow - updated) / 1000));
        return ageSeconds < 60 ? ageSeconds + "s ago" : Math.floor(ageSeconds / 60) + "m ago";
    }

    function providerBalanceText(usage) {
        if (!usage || typeof usage !== "object")
            return "";
        var dollars = root.validNumber(usage.balanceDollars);
        if (dollars !== null)
            return "$" + dollars.toFixed(2);
        var micros = root.validNumber(usage.balanceMicroCents);
        return micros !== null ? "$" + (micros / 100000000).toFixed(2) : "";
    }

    function validNumber(value) {
        if ((typeof value !== "number" && typeof value !== "string") || (typeof value === "string" && value.trim() === ""))
            return null;
        var number = Number(value);
        return isFinite(number) ? number : null;
    }

    function hasZenBalance(usage) {
        return !!usage && typeof usage === "object" && (root.validNumber(usage.balanceDollars) !== null || root.validNumber(usage.balanceMicroCents) !== null);
    }

    function barProviderText(provider) {
        if (!provider || !provider.usage)
            return "";
        var quota = root.barUsageWindow(root.sourceIdOf(provider), provider.usage);
        return quota ? Math.round(root.displayPercent(quota)) + "%" : root.providerBalanceText(provider.usage);
    }

    function barTooltipText() {
        var displayItems = root.displayBarProviders ? root.displayBarProviders() : root.barProviders;
        var details = displayItems.filter(function (provider) {
            return provider.provider !== "codex-aggregate";
        }).map(function (provider) {
            var id = root.sourceIdOf(provider);
            var quota = root.barUsageWindow(id, provider.usage);
            var details = (quota ? root.barWindowLabel(id, provider.usage) + " (" + root.usageDisplayMode + ")" : "Balance") + " " + root.barProviderText(provider);
            if (quota && typeof quota.resetsAt === "string") {
                var reset = root.formatTimeUntil(quota.resetsAt);
                if (reset)
                    details += " · resets " + reset;
            }
            var error = root.sourceError(id);
            var age = root.providerUpdatedLabel(id);
            if (error)
                details += " · " + error;
            else if (age)
                details += " · updated " + age;
            if (root.providerIsStale(id))
                details += " · stale";
            return root.sourceName(provider) + ": " + details;
        });
        if (displayItems.some(function (item) {
            return item.provider === "codex-aggregate";
        }))
            details.unshift(root.codexAggregateTooltip());
        return details.join("\n");
    }

    function validUsageWindow(value) {
        return !!value && typeof value === "object" && !Array.isArray(value) && root.validNumber(value.usedPercent) !== null;
    }

    function primaryUsage(usage) {
        if (!usage || typeof usage !== "object")
            return null;
        var value = usage.rolling || usage.primary || null;
        return root.validUsageWindow(value) ? value : null;
    }

    function claudeUsageWindow(usage, key) {
        if (!usage || typeof usage !== "object")
            return null;
        var value = usage[key];
        return root.validUsageWindow(value) ? value : null;
    }

    function providerUsageWindows(provider, usage) {
        var candidates = provider === "opencode-go" ? [["rolling", "Session", root.primaryUsage(usage)], ["weekly", "Weekly", root.secondaryUsage(usage)], ["monthly", "Monthly", root.tertiaryUsage(usage)]] : provider === "codex" ? [["primary", "Session", root.primaryUsage(usage)], ["secondary", "Weekly", root.secondaryUsage(usage)]] : provider === "claude" ? [["fiveHour", "5-hour", root.claudeUsageWindow(usage, "fiveHour")], ["sevenDay", "Weekly", root.claudeUsageWindow(usage, "sevenDay")], ["sonnet", "Sonnet", root.claudeUsageWindow(usage, "sonnet")], ["opus", "Opus", root.claudeUsageWindow(usage, "opus")]] : [];
        return candidates.filter(function (entry) {
            return root.validUsageWindow(entry[2]);
        }).map(function (entry) {
            return {
                key: entry[0],
                label: entry[1],
                window: entry[2]
            };
        });
    }

    function compactAccountSummary(item) {
        var windows = root.providerUsageWindows("codex", item && item.usage);
        return windows.map(function (entry) {
            var remaining = Math.max(0, Math.min(100, 100 - Number(entry.window.usedPercent)));
            var text = entry.label + " " + remaining.toFixed(0) + "% left";
            if (typeof entry.window.resetsAt === "string") {
                var reset = root.formatTimeUntil(entry.window.resetsAt);
                if (reset)
                    text += " · " + reset;
            }
            return text;
        }).join(" · ");
    }

    function sortCompactAccounts(accounts, mode) {
        mode = mode || root.codexAccountSort;
        return accounts.slice().sort(function (a, b) {
            if (mode === "default")
                return 0;
            var staleA = root.sourceIsStale(root.sourceIdOf(a)), staleB = root.sourceIsStale(root.sourceIdOf(b));
            if (staleA !== staleB)
                return staleA ? 1 : -1;
            function metric(item) {
                var windows = root.providerUsageWindows("codex", item && item.usage);
                var session = windows.find(function (w) {
                    return w.key === "primary";
                });
                if (mode === "headroom")
                    return session ? {
                        rank: 0,
                        value: 100 - Math.max(0, Math.min(100, Number(session.window.usedPercent)))
                    } : {
                        rank: 1,
                        value: 0
                    };
                var resets = windows.map(function (w) {
                    return Date.parse(w.window.resetsAt || "");
                }).filter(function (time) {
                    return Number.isFinite(time) && time > root.clockNow;
                });
                return resets.length ? {
                    rank: 0,
                    value: Math.min.apply(Math, resets)
                } : {
                    rank: 1,
                    value: 0
                };
            }
            var ma = metric(a), mb = metric(b);
            if (ma.rank !== mb.rank)
                return ma.rank - mb.rank;
            if (ma.value !== mb.value)
                return mode === "headroom" ? mb.value - ma.value : ma.value - mb.value;
            var ia = root.sourceIdOf(a), ib = root.sourceIdOf(b);
            return ia < ib ? -1 : ia > ib ? 1 : 0;
        });
    }

    function setCodexCompact(enabled) {
        if (typeof enabled !== "boolean")
            return false;
        return root.savePluginSetting("codexCompact", enabled);
    }

    function setCodexAccountSort(mode) {
        if (["default", "headroom", "reset"].indexOf(mode) === -1)
            return false;
        return root.savePluginSetting("codexAccountSort", mode);
    }

    function accountPace(item) {
        var id = root.sourceIdOf(item);
        if (!item || !item.usage || root.sourceIsStale(id))
            return null;
        var updated = root.providerUpdatedAt(id);
        if (!updated || root.clockNow - updated > Math.min(root.refreshIntervalMs * 2, 10 * 60 * 1000))
            return null;
        var window = root.barUsageWindow(id, item.usage);
        if (!window || typeof window.resetsAt !== "string")
            return null;
        var duration = root.validNumber(window.windowSeconds);
        var end = Date.parse(window.resetsAt);
        if (duration === null || duration <= 0 || !Number.isFinite(end))
            return null;
        var start = end - duration * 1000;
        if (root.clockNow <= start || root.clockNow >= end || root.clockNow - updated > 10 * 60 * 1000)
            return null;
        var elapsedPercent = (root.clockNow - start) / (end - start) * 100;
        var usedPercent = root.validNumber(window.usedPercent);
        if (usedPercent === null || usedPercent < 0 || usedPercent > 100)
            return null;
        return usedPercent / elapsedPercent;
    }

    function accountGroup(item) {
        var groups = root.pluginData && root.pluginData.accountGroups;
        var value = groups && groups[root.sourceIdOf(item)];
        return typeof value === "string" ? value : "";
    }

    function setAccountGroup(item, value) {
        var group = typeof value === "string" ? value.trim() : "";
        if (group.length > 32 || /[\u0000-\u001f\u007f<>]/.test(group))
            return false;
        var next = Object.assign({}, root.pluginData && root.pluginData.accountGroups || {});
        var id = root.sourceIdOf(item);
        if (group)
            next[id] = group;
        else
            delete next[id];
        return root.savePluginSetting("accountGroups", next);
    }

    function accountAttention(item) {
        var id = root.sourceIdOf(item);
        if (root.sourceIsStale(id))
            return "stale";
        if (!root.providerUpdatedAt(id))
            return "unknown";
        var windows = root.providerUsageWindows(root.sourceKind(id), item && item.usage);
        if (!windows.length)
            return "unknown";
        return windows.some(function (entry) {
            return Number(entry.window.usedPercent) >= 100;
        }) ? "exhausted" : "fresh";
    }

    function accountMatchesFilters(item) {
        var attention = root.accountAttentionFilter;
        if (attention !== "all" && root.accountAttention(item) !== attention)
            return false;
        var group = root.accountGroupFilter;
        return group === "all" || root.accountGroup(item).toLowerCase() === group.toLowerCase();
    }

    function setAccountAttentionFilter(filter) {
        if (["all", "fresh", "exhausted", "stale", "unknown"].indexOf(filter) === -1)
            return false;
        return root.savePluginSetting("accountAttentionFilter", filter);
    }

    function normalizeOpenRouter(data) {
        if (!Array.isArray(data))
            throw new Error("Expected a list");
        var rows = data.filter(function (item) {
            return item && typeof item === "object" && !Array.isArray(item) && item.provider === "openrouter" && item.usage && typeof item.usage === "object" && !Array.isArray(item.usage);
        }).map(function (item) {
            var usage = item.usage;
            if (usage.currency !== "USD")
                throw new Error("Unsupported currency");
            var row = {
                currency: "USD"
            };
            ["spendUsd", "dailySpendUsd", "weeklySpendUsd", "monthlySpendUsd", "limitUsd", "remainingUsd"].forEach(function (key) {
                if (usage[key] === undefined || usage[key] === null)
                    return;
                var value = root.validNumber(usage[key]);
                if (value === null || (key !== "remainingUsd" && value < 0))
                    throw new Error("Invalid amount");
                row[key] = value;
            });
            if (usage.hasLimit !== undefined) {
                if (typeof usage.hasLimit !== "boolean")
                    throw new Error("Invalid limit flag");
                row.hasLimit = usage.hasLimit;
            }
            if (usage.limitUsd === null && usage.hasLimit === false)
                row.hasLimit = false;
            if (typeof usage.limitUsd === "number" && usage.hasLimit === false)
                throw new Error("Conflicting limit data");
            if (usage.hasLimit === true && typeof usage.limitUsd !== "number")
                throw new Error("Missing reported limit");
            if (usage.limitReset !== undefined && usage.limitReset !== null) {
                if (typeof usage.limitReset !== "string")
                    throw new Error("Invalid reset cadence");
                row.limitReset = usage.limitReset;
            }
            if (usage.includesByok !== undefined) {
                if (typeof usage.includesByok !== "boolean")
                    throw new Error("Invalid BYOK flag");
                row.includesByok = usage.includesByok;
            }
            return row;
        });
        if (rows.length !== 1)
            throw new Error("Expected one OpenRouter result");
        return rows[0];
    }

    function validOpenRouterSourceId(value) {
        return typeof value === "string" && /^v1-[0-9a-f]{64}$/.test(value);
    }

    function normalizeOpenRouterReport(report) {
        if (!report || report.schemaVersion !== 1 || !Array.isArray(report.observations) || !Array.isArray(report.errors))
            throw new Error("Invalid normalized report");
        var matches = report.observations.filter(function (entry) {
            return entry && entry.provider === "openrouter";
        });
        if (matches.length !== 1)
            throw new Error("Expected one OpenRouter observation");
        var observation = matches[0];
        var observedAt = observation ? Date.parse(observation.observedAt) : NaN;
        if (!observation || (observation.sourceId !== null && !root.validOpenRouterSourceId(observation.sourceId)) || typeof observation.observedAt !== "string" || !Number.isFinite(observedAt) || observedAt > Date.now() || Date.now() - observedAt > 10 * 60 * 1000)
            throw new Error("Invalid OpenRouter snapshot");
        var usage = {
            currency: "USD"
        };
        var fields = {
            "": "spendUsd",
            daily: "dailySpendUsd",
            weekly: "weeklySpendUsd",
            monthly: "monthlySpendUsd"
        };
        (Array.isArray(observation.amounts) ? observation.amounts : []).forEach(function (amount) {
            if (!amount || amount.currency !== "USD")
                return;
            var period = amount.period === undefined || amount.period === null ? "" : amount.period;
            var cadence = observation.billing && typeof observation.billing.limitReset === "string" ? observation.billing.limitReset : "";
            var cadenceMatches = period === "" || (["daily", "weekly", "monthly"].indexOf(period) !== -1 && period === cadence);
            var key = amount.kind === "spend" ? fields[period] : amount.kind === "limit" && cadenceMatches ? "limitUsd" : amount.kind === "remaining" && cadenceMatches ? "remainingUsd" : "";
            if (!key)
                return;
            var value = root.validNumber(amount.value);
            if (value === null)
                throw new Error("Invalid OpenRouter amount");
            if (usage[key] !== undefined)
                throw new Error("Duplicate OpenRouter amount");
            usage[key] = value;
        });
        var billing = observation.billing;
        if (billing && typeof billing === "object" && !Array.isArray(billing)) {
            if (billing.hasLimit !== undefined)
                usage.hasLimit = billing.hasLimit;
            if (billing.limitReset !== undefined)
                usage.limitReset = billing.limitReset;
            if (billing.includesByok !== undefined)
                usage.includesByok = billing.includesByok;
        }
        return {
            usage: root.normalizeOpenRouter([
                {
                    provider: "openrouter",
                    usage: usage
                }
            ]),
            sourceId: observation.sourceId || "",
            observedAt: observation.observedAt
        };
    }

    function matchingOpenRouterFailureSource(report) {
        if (!report || !Array.isArray(report.errors))
            return "";
        var failure = report.errors.find(function (entry) {
            return entry && entry.provider === "openrouter";
        });
        return failure && root.validOpenRouterSourceId(failure.sourceId) ? failure.sourceId : "";
    }

    function openRouterReportFailure(message, report) {
        var failedSource = root.matchingOpenRouterFailureSource(report);
        root.openRouterLoading = false;
        if (root.openRouterUsage && root.openRouterSourceId && failedSource === root.openRouterSourceId) {
            root.openRouterStale = true;
            root.openRouterStatus = "Showing stale OpenRouter usage. " + message;
        } else {
            root.openRouterUsage = null;
            root.openRouterSourceId = "";
            root.openRouterObservedAt = "";
            root.openRouterStale = false;
            root.openRouterStatus = message;
        }
        openRouterWatchdog.stop();
    }

    function openRouterAmount(value) {
        return typeof value === "number" ? (value < 0 ? "-$" + Math.abs(value).toFixed(2) : "$" + value.toFixed(2)) : "";
    }

    function openRouterPeriod(label, key) {
        return root.openRouterUsage && typeof root.openRouterUsage[key] === "number" ? label + " " + root.openRouterAmount(root.openRouterUsage[key]) : "";
    }

    function openRouterExit(exitCode) {
        if (root.openRouterTimedOut)
            return;
        root.openRouterLoading = false;
        var report;
        try {
            report = JSON.parse(root.openRouterBuffer);
        } catch (error) {
            report = null;
        }
        if (exitCode !== 0) {
            var stderr = String(root.openRouterStderr || "").toLowerCase();
            var message = /not configured|not logged in|no credentials/.test(stderr) ? "OpenRouter is not configured. Run opentracker login openrouter, then retry." : !root.openRouterStarted ? "OpenTracker CLI is not installed. Install it, then retry." : /unknown command|unknown subcommand|unknown provider/.test(stderr) ? "Update OpenTracker to add OpenRouter support." : "Could not load OpenRouter usage. Check the API key and try again.";
            root.openRouterReportFailure(message, report);
            return;
        }
        try {
            var snapshot = root.normalizeOpenRouterReport(report);
            var sameSourceFailure = root.matchingOpenRouterFailureSource(report) === snapshot.sourceId;
            if (sameSourceFailure) {
                root.openRouterReportFailure("The provider returned an incomplete report. Try again.", report);
                return;
            }
            root.openRouterUsage = snapshot.usage;
            root.openRouterSourceId = snapshot.sourceId;
            root.openRouterObservedAt = snapshot.observedAt;
            root.openRouterStale = false;
            root.openRouterStatus = "";
        } catch (error) {
            root.openRouterReportFailure("OpenTracker returned OpenRouter data this view cannot read. Update it, then retry.", report);
        }
    }

    function fetchOpenRouter() {
        if (root.openRouterLoading || root.openRouterAwaitingExit)
            return false;
        root.openRouterLoading = true;
        root.openRouterStatus = "Loading OpenRouter usage…";
        root.openRouterBuffer = "";
        root.openRouterStderr = "";
        root.openRouterStarted = false;
        root.openRouterTimedOut = false;
        root.openRouterStale = false;
        procOpenRouter.running = true;
        if (procOpenRouter.running)
            openRouterWatchdog.restart();
        else {
            root.openRouterLoading = false;
            root.openRouterStatus = "OpenTracker CLI could not start. Install it, then retry.";
        }
        return true;
    }

    function secondaryUsage(usage) {
        if (!usage || typeof usage !== "object")
            return null;
        var value = usage.weekly || usage.secondary || null;
        return root.validUsageWindow(value) ? value : null;
    }

    function tertiaryUsage(usage) {
        if (!usage || typeof usage !== "object")
            return null;
        var value = usage.monthly || null;
        return root.validUsageWindow(value) ? value : null;
    }

    function primaryLabel(provider) {
        return provider === "codex" ? "Session" : "Session";
    }

    function secondaryLabel(provider) {
        return provider === "codex" ? "Weekly" : "Weekly";
    }

    function mergeProviders() {
        root.providers = root.opencodeProviders.concat(root.openaiProviders, root.claudeProviders);
    }

    function inspectFamilyOutput(target, raw) {
        if (!raw || !raw.trim())
            throw new Error("Empty output");
        var data = JSON.parse(raw);
        if (!Array.isArray(data))
            data = [data];
        var normalized = [];
        var invalidIds = ({});
        var hasInvalid = false;
        data.forEach(function (item) {
            if (!item || typeof item !== "object" || Array.isArray(item)) {
                hasInvalid = true;
                return;
            }
            var kind, sourceId, origin, usage, accountLabel = "", sourceEmailParts = null, aliasEligible = false;
            if (item.provider === target) {
                kind = target;
                sourceId = target;
                origin = "local";
                sourceEmailParts = root.emailParts(item.usage && item.usage.accountEmail);
                accountLabel = sourceEmailParts ? root.maskEmailParts(sourceEmailParts, "prefix", "*", 3) : "";
                usage = root.safeUsage(item.usage);
            } else if (item.provider === "cliproxyapi" && item.usage && item.usage.accountProvider === target) {
                kind = target;
                var identity = item.usage.authIndex;
                if (target === "codex" && typeof identity === "undefined")
                    identity = item.usage.accountId;
                aliasEligible = target === "codex" && typeof item.usage.authIndex === "string" && /^[A-Za-z0-9._-]+$/.test(item.usage.authIndex);
                sourceId = typeof identity === "string" ? "cliproxyapi:" + target + ":" + identity : "";
                if (!root.validSourceId(sourceId)) {
                    hasInvalid = true;
                    return;
                }
                origin = "cliproxyapi";
                sourceEmailParts = root.emailParts(item.usage.accountEmail || (item.usage.usage && item.usage.usage.accountEmail));
                accountLabel = sourceEmailParts ? root.maskEmailParts(sourceEmailParts, "prefix", "*", 3) : "";
                usage = root.safeUsage(item.usage.usage);
            } else if (item.provider === "cliproxyapi") {
                hasInvalid = true;
                return;
            } else
                return;
            if (item.error || !usage || typeof usage !== "object" || Array.isArray(usage) || root.availableBarWindows(kind, usage).length === 0) {
                hasInvalid = true;
                if (sourceId)
                    invalidIds[sourceId] = true;
                return;
            }
            normalized.push({
                provider: kind,
                sourceId: sourceId,
                origin: origin,
                usage: usage,
                accountLabel: accountLabel,
                sourceEmailParts: sourceEmailParts,
                aliasEligible: aliasEligible
            });
        });
        var seen = ({});
        normalized = normalized.filter(function (entry) {
            if (seen[entry.sourceId])
                return false;
            seen[entry.sourceId] = true;
            return true;
        });
        normalized.sort(function (a, b) {
            return a.origin === b.origin ? (a.sourceId < b.sourceId ? -1 : a.sourceId > b.sourceId ? 1 : 0) : a.origin === "local" ? -1 : 1;
        });
        return {
            items: normalized,
            invalidIds: invalidIds,
            hasInvalid: hasInvalid
        };
    }

    function normalizeFamilyOutput(target, raw) {
        var result = root.inspectFamilyOutput(target, raw);
        var normalized = result.items;
        if (!normalized.length)
            throw new Error("No valid account data");
        return normalized;
    }

    function commitFamilyOutput(target, inspection, partial) {
        var previous = target === "codex" ? root.openaiProviders : root.claudeProviders;
        var known = ({});
        inspection.items.forEach(function (entry) {
            known[entry.sourceId] = true;
        });
        var next = inspection.items.slice();
        if (partial)
            previous.forEach(function (entry) {
                if (!known[root.sourceIdOf(entry)])
                    next.push(entry);
            });
        next.sort(function (a, b) {
            return a.origin === b.origin ? (root.sourceIdOf(a) < root.sourceIdOf(b) ? -1 : root.sourceIdOf(a) > root.sourceIdOf(b) ? 1 : 0) : a.origin === "local" ? -1 : 1;
        });
        if (target === "codex")
            root.openaiProviders = next;
        else
            root.claudeProviders = next;
        var times = Object.assign({}, root.providerTimes);
        var errors = Object.assign({}, root.providerErrors);
        var stale = Object.assign({}, root.providerStale);
        next.forEach(function (entry) {
            var id = root.sourceIdOf(entry);
            if (known[id]) {
                times[id] = Date.now();
                errors[id] = "";
                delete stale[id];
            } else if (partial)
                stale[id] = true;
        });
        Object.keys(inspection.invalidIds).forEach(function (id) {
            if (!known[id])
                stale[id] = true;
        });
        if (!partial)
            Object.keys(stale).forEach(function (id) {
                if (root.sourceKind(id) === target)
                    delete stale[id];
            });
        if (known[target])
            times[target] = Date.now();
        root.providerTimes = times;
        root.providerErrors = errors;
        root.providerStale = stale;
        root.setProviderError(target, partial ? "partial" : "");
        root.mergeProviders();
        root.opencodeError = root.providerError("opencode-go") || root.providerError("opencode-zen");
        root.openaiError = root.providerError("codex");
        root.claudeError = root.providerError("claude");
        root.hasError = root.opencodeError !== "" || root.openaiError !== "" || root.claudeError !== "";
        root.errorMessage = root.currentError();
        root.lastUpdated = Qt.formatDateTime(new Date(), "hh:mm:ss");
        inspection.items.forEach(function (entry) {
            root.evaluateProviderAlerts(entry.sourceId);
        });
        return true;
    }

    function markFamilyStale(target, category) {
        var previous = target === "codex" ? root.openaiProviders : root.claudeProviders;
        var stale = Object.assign({}, root.providerStale);
        previous.forEach(function (entry) {
            stale[root.sourceIdOf(entry)] = true;
        });
        root.providerStale = stale;
        root.setProviderError(target, category);
    }

    function parseProviderOutput(target, raw) {
        if (!raw || !raw.trim())
            throw new Error("Empty output");
        var data = JSON.parse(raw);
        if (target === "codex" || target === "claude") {
            var inspection = root.inspectFamilyOutput(target, raw);
            if (!inspection.items.length || inspection.hasInvalid)
                throw new Error("Provider account data is invalid");
            return root.commitFamilyOutput(target, inspection, false);
        }
        if (!Array.isArray(data))
            data = [data];
        data = data.filter(function (item) {
            return item && typeof item === "object" && !Array.isArray(item) && item.provider === target;
        });
        if (data.length === 0)
            throw new Error("No provider data for " + target);
        for (var i = 0; i < data.length; i++) {
            var item = data[i];
            if (item.error)
                throw new Error("Provider returned an error");
            if (!item.usage || typeof item.usage !== "object" || Array.isArray(item.usage))
                throw new Error("Provider usage is missing or invalid");
            if (target === "opencode-zen") {
                if (!root.hasZenBalance(item.usage))
                    throw new Error("Zen balance is missing or invalid");
            } else if ((target === "claude" ? root.providerUsageWindows(target, item.usage).length : root.availableBarWindows(target, item.usage).length) === 0) {
                throw new Error("Quota window is missing or invalid");
            }
        }
        if (target === "codex") {
            root.openaiProviders = data;
        } else if (target === "claude") {
            root.claudeProviders = data;
        } else {
            root.opencodeProviders = root.opencodeProviders.filter(function (item) {
                return item.provider !== target;
            }).concat(data).sort(function (a, b) {
                return (a.provider === "opencode-go" ? 0 : 1) - (b.provider === "opencode-go" ? 0 : 1);
            });
        }
        var times = Object.assign({}, root.providerTimes);
        times[target] = Date.now();
        root.providerTimes = times;
        root.setProviderError(target, "");
        root.opencodeError = root.providerError("opencode-go") || root.providerError("opencode-zen");
        root.openaiError = root.providerError("codex");
        root.claudeError = root.providerError("claude");
        root.mergeProviders();
        root.hasError = root.opencodeError !== "" || root.openaiError !== "" || root.claudeError !== "";
        root.errorMessage = root.currentError();
        root.lastUpdated = Qt.formatDateTime(new Date(), "hh:mm:ss");
        root.evaluateProviderAlerts(target);
    }

    function alertWindows(provider, usage) {
        var kind = root.sourceKind(provider);
        var windows = [];
        if (kind === "claude")
            return root.providerUsageWindows(kind, usage).map(function (entry) {
                return {
                    key: provider + ":" + entry.key,
                    label: (provider === kind ? "Claude " : "Claude proxy account ") + entry.label,
                    window: entry.window
                };
            });
        var candidates = kind === "opencode-go" ? [["rolling", root.primaryUsage(usage)], ["weekly", root.secondaryUsage(usage)], ["monthly", root.tertiaryUsage(usage)]] : [["primary", root.primaryUsage(usage)], ["secondary", root.secondaryUsage(usage)]];
        candidates.forEach(function (entry) {
            if (root.validUsageWindow(entry[1]))
                windows.push({
                    key: provider + ":" + entry[0],
                    label: (provider === "codex" ? "Codex " : provider === "opencode-go" ? "Opencode Go " : "Codex proxy account ") + entry[0],
                    window: entry[1]
                });
        });
        return windows;
    }

    function alertState() {
        if (!root.pluginService || typeof root.pluginService.loadPluginState !== "function")
            return {
                sources: ({}),
                sourcePrefs: ({}),
                pending: []
            };
        var state = root.pluginService.loadPluginState(root.pluginId, "alertState", null);
        if (!state || typeof state !== "object")
            state = {};
        else
            state = JSON.parse(JSON.stringify(state));
        if (!state.sources || typeof state.sources !== "object")
            state.sources = ({});
        if (!state.sourcePrefs || typeof state.sourcePrefs !== "object")
            state.sourcePrefs = ({});
        if (!Array.isArray(state.pending))
            state.pending = [];
        return state;
    }

    function alertPrefs() {
        return JSON.stringify([root.notificationsEnabled, root.zenBalanceThreshold]);
    }

    function removeAlertReservation(state, token) {
        state.pending = (state.pending || []).filter(function (pending) {
            return pending.token !== token;
        });
    }

    function saveAlertState(state) {
        root.pluginService.savePluginState(root.pluginId, "alertState", state);
    }

    function baselineAlertSource(state, provider, usage) {
        var source = {
            windows: ({})
        };
        if (provider === "opencode-zen") {
            var dollars = root.validNumber(usage.balanceDollars);
            source.zen = dollars !== null ? dollars : root.validNumber(usage.balanceMicroCents) / 100000000;
        } else {
            root.alertWindows(provider, usage).forEach(function (entry) {
                var used = Math.max(0, Math.min(100, Number(entry.window.usedPercent)));
                source.windows[entry.key] = {
                    used: used,
                    resetsAt: entry.window.resetsAt || "",
                    sent80: used >= 80,
                    sent95: used >= 95
                };
            });
        }
        state.sources[provider] = source;
        state.sourcePrefs[provider] = root.alertPrefs();
    }

    function evaluateProviderAlerts(provider) {
        if (!root.pluginService || typeof root.pluginService.savePluginState !== "function")
            return;
        var state = root.alertState();
        var prefs = root.alertPrefs();
        state.pending = state.pending.filter(function (pending) {
            return Date.now() - pending.time < 180000;
        });
        var item;
        var kind = root.sourceKind(provider);
        if (kind === "opencode-zen")
            item = root.opencodeProviders.find(function (entry) {
                return entry.provider === provider && !entry.error && root.hasZenBalance(entry.usage);
            });
        else {
            var sourceProviders = kind === "codex" ? root.openaiProviders : kind === "claude" ? root.claudeProviders : root.opencodeProviders;
            item = sourceProviders.find(function (entry) {
                return root.sourceIdOf(entry) === provider && !entry.error && root.alertWindows(provider, entry.usage).length > 0;
            });
        }
        if (!item)
            return;
        if (root.sourceAlertsMuted(provider) || !root.notificationsEnabled || state.sourcePrefs[provider] !== prefs) {
            root.removeAlertReservationForProvider(state, provider);
            root.baselineAlertSource(state, provider, item.usage);
            root.saveAlertState(state);
            return;
        }
        if (state.pending.some(function (pending) {
            return pending.provider === provider;
        }))
            return;
        var priorSource = state.sources[provider] ? JSON.parse(JSON.stringify(state.sources[provider])) : null;
        var events = [];
        if (kind === "opencode-zen") {
            var sourceState = state.sources[provider] || {};
            var balance = root.validNumber(item.usage.balanceDollars);
            if (balance === null)
                balance = root.validNumber(item.usage.balanceMicroCents) / 100000000;
            if (sourceState.zen !== undefined && sourceState.zen > root.zenBalanceThreshold && balance <= root.zenBalanceThreshold) {
                events.push({
                    provider: provider,
                    body: "Balance is $" + balance.toFixed(2) + " (threshold $" + root.zenBalanceThreshold.toFixed(2) + ")"
                });
            }
            sourceState.zen = balance;
            state.sources[provider] = sourceState;
        } else {
            var sourceState = state.sources[provider] || {
                windows: ({})
            };
            if (!sourceState.windows)
                sourceState.windows = ({});
            root.alertWindows(provider, item.usage).forEach(function (entry) {
                var used = Math.max(0, Math.min(100, Number(entry.window.usedPercent)));
                var old = sourceState.windows[entry.key];
                var resetAt = entry.window.resetsAt || "";
                var newCycle = !old || (resetAt !== (old.resetsAt || "") && (resetAt || old.resetsAt));
                var crossed = [];
                if (newCycle) {
                    old = {
                        used: used,
                        resetsAt: entry.window.resetsAt || "",
                        sent80: used >= 80,
                        sent95: used >= 95
                    };
                } else {
                    if (!old.sent95 && used >= 95 && old.used < 95) {
                        crossed.push(95);
                        old.sent80 = true;
                        old.sent95 = true;
                    } else if (!old.sent80 && used >= 80 && old.used < 80) {
                        crossed.push(80);
                        old.sent80 = true;
                    }
                    if (used < 80)
                        old.sent80 = false;
                    if (used < 95)
                        old.sent95 = false;
                    old.used = used;
                    old.resetsAt = entry.window.resetsAt || "";
                }
                if (crossed.length)
                    events.push({
                        provider: provider,
                        key: entry.key,
                        label: entry.label,
                        used: used,
                        resetsAt: entry.window.resetsAt || "",
                        sent80: old.sent80,
                        sent95: old.sent95,
                        thresholds: crossed
                    });
                sourceState.windows[entry.key] = old;
            });
            state.sources[provider] = sourceState;
        }
        if (events.length) {
            if (root.alertQueue.length >= 3) {
                if (priorSource)
                    state.sources[provider] = priorSource;
                else
                    delete state.sources[provider];
                root.saveAlertState(state);
                return;
            }
            var body = kind === "opencode-zen" ? events[0].body : events.map(function (entry) {
                return entry.label + " " + entry.used + "% used; threshold " + entry.thresholds.join(" and ");
            }).join("\n");
            var desired = JSON.parse(JSON.stringify(state.sources[provider]));
            if (priorSource)
                state.sources[provider] = priorSource;
            else
                delete state.sources[provider];
            var pending = {
                token: String(Date.now()) + ":" + provider + ":" + Math.random(),
                provider: provider,
                prefs: prefs,
                time: Date.now(),
                body: body,
                desired: desired
            };
            state.pending.push({
                token: pending.token,
                provider: provider,
                prefs: prefs,
                time: pending.time
            });
            root.saveAlertState(state);
            root.alertQueue = root.alertQueue.concat([pending]);
            root.startNextAlert();
            return;
        }
        state.sourcePrefs[provider] = prefs;
        root.saveAlertState(state);
    }

    function sourceAlertsMuted(sourceId) {
        var mutes = root.pluginData && root.pluginData.accountAlertMutes;
        return root.validSourceId(sourceId) && !!(mutes && mutes[sourceId] === true);
    }

    function setSourceAlertsMuted(sourceId, muted) {
        if (!root.validSourceId(sourceId) || typeof muted !== "boolean")
            return false;
        var mutes = Object.assign({}, root.pluginData && root.pluginData.accountAlertMutes || {});
        if (muted)
            mutes[sourceId] = true;
        else
            delete mutes[sourceId];
        if (!root.savePluginSetting("accountAlertMutes", mutes))
            return false;
        var state = root.alertState();
        root.removeAlertReservationForProvider(state, sourceId);
        root.alertQueue = root.alertQueue.filter(function (entry) {
            return entry.provider !== sourceId;
        });
        var item = root.providers.find(function (entry) {
            return root.sourceIdOf(entry) === sourceId;
        });
        if (item)
            root.baselineAlertSource(state, sourceId, item.usage);
        root.saveAlertState(state);
        return true;
    }

    function removeAlertReservationForProvider(state, provider) {
        state.pending = state.pending.filter(function (pending) {
            return pending.provider !== provider;
        });
    }

    function startNextAlert() {
        if (root.alertProcessBusy)
            return;
        while (root.alertQueue.length > 0) {
            var candidate = root.alertQueue[0];
            var candidateState = root.alertState();
            var reservation = candidateState.pending.find(function (pending) {
                return pending.token === candidate.token;
            });
            if (root.notificationsEnabled && !root.sourceAlertsMuted(candidate.provider) && candidate.prefs === root.alertPrefs() && reservation && reservation.prefs === candidate.prefs)
                break;
            root.alertQueue = root.alertQueue.slice(1);
            root.removeAlertReservation(candidateState, candidate.token);
            root.saveAlertState(candidateState);
        }
        if (root.alertQueue.length === 0)
            return;
        var next = root.alertQueue[0];
        root.alertQueue = root.alertQueue.slice(1);
        root.alertProcessBusy = true;
        root.alertTimedOut = false;
        root.alertActiveRecord = next;
        root.alertOutput = "";
        alertWatchdog.interval = root.alertTimeoutMs;
        alertWatchdog.restart();
        procAlert.command = ["dms", "notify", "-a", "OpenTrackerBar", "-u", "normal", "-i", "monitoring", next.provider === "opencode-zen" ? "Zen balance low" : "Quota alert", next.body];
        procAlert.running = true;
    }

    function finishAlert(exitCode, timedOut) {
        if (!root.alertProcessBusy)
            return;
        alertWatchdog.stop();
        var record = root.alertActiveRecord;
        if (record) {
            var state = root.alertState();
            var reservation = state.pending.find(function (pending) {
                return pending.token === record.token;
            });
            var currentPrefs = root.alertPrefs();
            var current = root.notificationsEnabled && !root.sourceAlertsMuted(record.provider) && record.prefs === currentPrefs && reservation && reservation.prefs === record.prefs;
            if (exitCode === 0 && !timedOut && !root.alertTimedOut && current) {
                state.sources[record.provider] = record.desired;
                state.sourcePrefs[record.provider] = record.prefs;
            } else if (exitCode !== 0 || timedOut || root.alertTimedOut) {
                console.warn("opentracker: alert sender failed for " + root.sourceKind(record.provider) + " (exit " + exitCode + (timedOut || root.alertTimedOut ? ", timeout" : "") + ")");
            }
            root.removeAlertReservation(state, record.token);
            root.saveAlertState(state);
        }
        root.alertActiveRecord = null;
        root.alertProcessBusy = false;
        root.alertTimedOut = false;
        root.startNextAlert();
    }

    function setProviderError(target, message) {
        var errors = Object.assign({}, root.providerErrors);
        errors[target] = message;
        root.providerErrors = errors;
    }

    function finishFetch(target, exitCode, raw, reason) {
        if (!root.fetchActive[target])
            return;
        reason = reason || root.fetchTimeouts[target] || "";
        var timeouts = Object.assign({}, root.fetchTimeouts);
        timeouts[target] = "";
        root.fetchTimeouts = timeouts;
        var fetchWasStarted = root.fetchStarted[target] === true;
        var active = Object.assign({}, root.fetchActive);
        active[target] = false;
        root.fetchActive = active;
        root.pendingFetches = Math.max(0, root.pendingFetches - 1);
        root.isLoading = root.pendingFetches > 0;

        if ((exitCode === 0 || exitCode === 1) && raw && raw.trim().length > 0 && !reason && (target === "codex" || target === "claude")) {
            try {
                var inspection = root.inspectFamilyOutput(target, raw);
                if (!inspection.items.length && !inspection.hasInvalid)
                    throw new Error("No valid account data");
                root.commitFamilyOutput(target, inspection, exitCode === 1 || inspection.hasInvalid);
            } catch (e) {
                root.markFamilyStale(target, "invalid-output");
            }
        } else if (exitCode === 0 && raw && raw.trim().length > 0 && !reason) {
            try {
                root.parseProviderOutput(target, raw);
            } catch (e) {
                if (target === "codex" || target === "claude")
                    root.markFamilyStale(target, "invalid-output");
                else
                    root.setProviderError(target, "invalid-output");
            }
        } else {
            var category = root.classifyProviderFailure(target, root.fetchStderr[target], exitCode, fetchWasStarted, reason);
            if (exitCode === 0 && (!raw || !raw.trim()))
                category = "empty-output";
            if (target === "codex" || target === "claude")
                root.markFamilyStale(target, category);
            else
                root.setProviderError(target, category);
        }
        var started = Object.assign({}, root.fetchStarted);
        started[target] = false;
        root.fetchStarted = started;
        var stderr = Object.assign({}, root.fetchStderr);
        stderr[target] = "";
        root.fetchStderr = stderr;

        root.opencodeError = root.providerError("opencode-go") || root.providerError("opencode-zen");
        root.openaiError = root.providerError("codex");
        root.claudeError = root.providerError("claude");
        root.hasError = root.opencodeError !== "" || root.openaiError !== "" || root.claudeError !== "";
        root.errorMessage = root.currentError();
    }

    function timeoutFetch(target, process) {
        if (!root.fetchActive[target])
            return;
        var processId = Number(process.processId);
        var hasProcess = isFinite(processId) && processId > 0;
        if (hasProcess)
            root.markFetchStarted(target);
        var timeouts = Object.assign({}, root.fetchTimeouts);
        timeouts[target] = "Timed out after 30 seconds";
        root.fetchTimeouts = timeouts;
        var awaiting = Object.assign({}, root.fetchAwaitingExit);
        awaiting[target] = hasProcess;
        root.fetchAwaitingExit = awaiting;
        if (hasProcess)
            process.signal(9);
        else
            process.running = false;
        root.finishFetch(target, -1, "", timeouts[target]);
    }

    function startFetch(target, process, force) {
        if (process.running || root.fetchActive[target] || root.fetchAwaitingExit[target])
            return;
        var active = Object.assign({}, root.fetchActive);
        active[target] = true;
        root.fetchActive = active;
        var timeouts = Object.assign({}, root.fetchTimeouts);
        timeouts[target] = "";
        root.fetchTimeouts = timeouts;
        var started = Object.assign({}, root.fetchStarted);
        started[target] = false;
        root.fetchStarted = started;
        var stderr = Object.assign({}, root.fetchStderr);
        stderr[target] = "";
        root.fetchStderr = stderr;
        root.pendingFetches++;
        root.isLoading = true;
        if (target === "opencode-go")
            root.opencodeJsonBuffer = "";
        else if (target === "opencode-zen")
            root.opencodeZenJsonBuffer = "";
        else if (target === "codex")
            root.openaiJsonBuffer = "";
        else
            root.claudeJsonBuffer = "";
        process.command = ["opentracker", "fetch", target].concat(force ? ["--force"] : []);
        process.running = true;
        if (target === "opencode-go")
            watchdogGo.restart();
        else if (target === "opencode-zen")
            watchdogZen.restart();
        else if (target === "codex")
            watchdogCodex.restart();
        else
            watchdogClaude.restart();
    }

    function markFetchStarted(target) {
        var started = Object.assign({}, root.fetchStarted);
        started[target] = true;
        root.fetchStarted = started;
    }

    function appendFetchStderr(target, text) {
        var stderr = Object.assign({}, root.fetchStderr);
        stderr[target] = String(String(stderr[target] || "") + String(text || "")).slice(-4096);
        root.fetchStderr = stderr;
    }

    function refreshProvider(provider, force) {
        if (provider === "opencode-go")
            root.startFetch(provider, procOpencode, force === true);
        else if (provider === "opencode-zen")
            root.startFetch(provider, procOpencodeZen, force === true);
        else if (provider === "codex")
            root.startFetch(provider, procOpenai, force === true);
        else if (provider === "claude")
            root.startFetch(provider, procClaude, force === true);
        else
            return false;
        return true;
    }

    function localDayBounds(now) {
        var date = new Date(now);
        var from = new Date(date.getFullYear(), date.getMonth(), date.getDate()).getTime();
        return {
            from: from,
            to: new Date(date.getFullYear(), date.getMonth(), date.getDate() + 1).getTime()
        };
    }

    function parseLocalStats(raw, now) {
        if (!raw || raw.length > 32768)
            return null;
        var value;
        try {
            value = JSON.parse(raw);
        } catch (error) {
            return null;
        }
        if (!value || value.source !== "opencode-local" || value.period !== "today" || !Number.isSafeInteger(value.totalTokens) || value.totalTokens < 0 || !Number.isSafeInteger(value.sessions) || value.sessions < 0 || !value.range || !Number.isSafeInteger(value.range.from) || !Number.isSafeInteger(value.range.to))
            return null;
        var bounds = root.localDayBounds(now);
        var dayStart = bounds.from;
        var tolerance = 60000;
        if (value.range.from < bounds.from || value.range.from >= bounds.to || value.range.to < value.range.from || value.range.to > now + tolerance || value.range.to >= bounds.to)
            return null;
        if (typeof value.updatedAt !== "string" || !/^\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d(?:\.\d+)?Z$/.test(value.updatedAt) || !Number.isFinite(Date.parse(value.updatedAt)) || Date.parse(value.updatedAt) < dayStart || Date.parse(value.updatedAt) >= bounds.to || Date.parse(value.updatedAt) > now + tolerance)
            return null;
        return {
            source: value.source,
            period: value.period,
            totalTokens: value.totalTokens,
            sessions: value.sessions,
            updatedAt: value.updatedAt,
            range: {
                from: value.range.from,
                to: value.range.to
            }
        };
    }

    function ensureLocalStats() {
        if (!root.localStatsEnabled || !root.interactionActive || root.activeTab !== "opencode")
            return false;
        root.invalidateLocalStatsForDay();
        if (root.localStatsLoading || (root.localStatsUpdatedAt > 0 && Date.now() - root.localStatsUpdatedAt < 300000))
            return false;
        return root.refreshLocalStats(false);
    }

    function invalidateLocalStatsForDay() {
        if (!root.localStats)
            return false;
        var bounds = root.localDayBounds(root.clockNow);
        if (root.localStats.range && root.localStats.range.from >= bounds.from && root.localStats.range.from < bounds.to)
            return false;
        root.localStats = null;
        root.localStatsUpdatedAt = 0;
        return true;
    }

    function refreshLocalStats(force) {
        if (!root.localStatsEnabled || !root.interactionActive || root.activeTab !== "opencode" || root.localStatsLoading || root.localStatsAwaitingExit)
            return false;
        root.localStatsLoading = true;
        root.localStatsError = "";
        root.localStatsBuffer = "";
        root.localStatsStderr = "";
        root.localStatsStarted = false;
        procLocalStats.command = ["opentracker", "stats", "opencode"].concat(force === true ? ["--force"] : []);
        procLocalStats.running = true;
        localStatsWatchdog.restart();
        return true;
    }

    function finishLocalStats(exitCode, timedOut) {
        if (!root.localStatsLoading)
            return;
        localStatsWatchdog.stop();
        root.localStatsLoading = false;
        var parsed = exitCode === 0 && !timedOut ? root.parseLocalStats(root.localStatsBuffer, Date.now()) : null;
        if (parsed) {
            root.localStats = parsed;
            root.localStatsUpdatedAt = Date.parse(parsed.updatedAt);
            root.localStatsError = "";
        } else {
            root.localStatsError = exitCode !== 0 && root.localStatsNeedsUpgrade(root.localStatsStderr, root.localStatsStarted) ? "Update opentracker and OpenCode to enable local statistics" : exitCode !== 0 && root.localStatsMissingBinary() ? "OpenCode CLI was not found — install it or add it to PATH" : timedOut ? "Local statistics request timed out" : "Local statistics are unavailable";
        }
        root.localStatsBuffer = "";
        root.localStatsStderr = "";
    }

    function localStatsMissingBinary() {
        return String(root.localStatsBuffer || "").indexOf("OpenCode CLI was not found") !== -1;
    }

    function localStatsNeedsUpgrade(stderr, started) {
        if (!started)
            return true;
        var text = String(stderr || "").slice(0, 4096).toLowerCase();
        return /unknown\s+command[^\n]*\bstats\b|(?:unsupported|unrecognized|unknown (?:option|flag))[^\n]*(?:--standalone|--json)|(?:--standalone|--json)[^\n]*(?:unsupported|unrecognized|unknown)/.test(text);
    }

    function timeoutLocalStats() {
        if (!root.localStatsLoading)
            return;
        var pid = Number(procLocalStats.processId);
        if (isFinite(pid) && pid > 0)
            root.localStatsStarted = true;
        root.localStatsAwaitingExit = isFinite(pid) && pid > 0;
        if (root.localStatsAwaitingExit)
            procLocalStats.signal(9);
        else
            procLocalStats.running = false;
        root.finishLocalStats(-1, true);
    }

    function formatTimeUntil(iso) {
        if (typeof iso !== "string" || !iso)
            return "";
        var parts = iso.match(/^(\d{4})-(\d{2})-(\d{2})T(\d{2}):(\d{2}):(\d{2})(?:\.\d+)?Z$/);
        var targetMs;
        if (parts) {
            var year = parseInt(parts[1], 10);
            var month = parseInt(parts[2], 10) - 1;
            var day = parseInt(parts[3], 10);
            var hour = parseInt(parts[4], 10);
            var minute = parseInt(parts[5], 10);
            var second = parseInt(parts[6], 10);
            targetMs = Date.UTC(year, month, day, hour, minute, second, 0);
        } else {
            var d = new Date(iso);
            if (isNaN(d.getTime()))
                return "";
            targetMs = d.getTime();
        }
        var diff = targetMs - root.clockNow;
        if (diff <= 0)
            return "now";
        var mins = Math.floor(diff / 60000);
        if (mins < 60)
            return mins + "m";
        var hrs = Math.floor(mins / 60);
        if (hrs < 24)
            return hrs + "h " + (mins % 60) + "m";
        var days = Math.floor(hrs / 24);
        return days + "d " + (hrs % 24) + "h";
    }

    // === Usage fetch ===
    Process {
        id: procOpencode
        command: ["opentracker", "fetch", "opencode-go"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.opencodeJsonBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => root.appendFetchStderr("opencode-go", line)
        }
        onStarted: root.markFetchStarted("opencode-go")
        onExited: exitCode => {
            var awaiting = Object.assign({}, root.fetchAwaitingExit);
            awaiting["opencode-go"] = false;
            root.fetchAwaitingExit = awaiting;
            root.finishFetch("opencode-go", exitCode, root.opencodeJsonBuffer);
            root.opencodeJsonBuffer = "";
            watchdogGo.stop();
        }
    }

    Process {
        id: procOpencodeZen
        command: ["opentracker", "fetch", "opencode-zen"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.opencodeZenJsonBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => root.appendFetchStderr("opencode-zen", line)
        }
        onStarted: root.markFetchStarted("opencode-zen")
        onExited: exitCode => {
            var awaiting = Object.assign({}, root.fetchAwaitingExit);
            awaiting["opencode-zen"] = false;
            root.fetchAwaitingExit = awaiting;
            root.finishFetch("opencode-zen", exitCode, root.opencodeZenJsonBuffer);
            root.opencodeZenJsonBuffer = "";
            watchdogZen.stop();
        }
    }

    Process {
        id: procOpenai
        command: ["opentracker", "fetch", "codex"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.openaiJsonBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => root.appendFetchStderr("codex", line)
        }
        onStarted: root.markFetchStarted("codex")
        onExited: exitCode => {
            var awaiting = Object.assign({}, root.fetchAwaitingExit);
            awaiting.codex = false;
            root.fetchAwaitingExit = awaiting;
            root.finishFetch("codex", exitCode, root.openaiJsonBuffer);
            root.openaiJsonBuffer = "";
            watchdogCodex.stop();
        }
    }

    Process {
        id: procClaude
        command: ["opentracker", "fetch", "claude"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.claudeJsonBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => root.appendFetchStderr("claude", line)
        }
        onStarted: root.markFetchStarted("claude")
        onExited: exitCode => {
            var awaiting = Object.assign({}, root.fetchAwaitingExit);
            awaiting.claude = false;
            root.fetchAwaitingExit = awaiting;
            root.finishFetch("claude", exitCode, root.claudeJsonBuffer);
            root.claudeJsonBuffer = "";
            watchdogClaude.stop();
        }
    }

    Process {
        id: procSubscriptions
        command: ["opentracker", "subscriptions", "codex"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.subscriptionsBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => {
                root.subscriptionsStderr = (root.subscriptionsStderr + line + "\n").slice(-4096);
            }
        }
        onStarted: root.subscriptionsStarted = true
        onExited: exitCode => {
            var staleExit = root.subscriptionExitIsStale(root.subscriptionsTimedOut, root.subscriptionsAwaitingExit);
            root.subscriptionsAwaitingExit = false;
            if (staleExit) {
                root.subscriptionsTimedOut = false;
                return;
            }
            root.finishSubscriptions(exitCode);
        }
    }

    Process {
        id: procOpenRouter
        command: ["opentracker", "fetch", "openrouter", "--force", "--format", "normalized", "--include-source"]
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.openRouterBuffer += data;
            }
        }
        stderr: SplitParser {
            onRead: line => {
                root.openRouterStderr = (root.openRouterStderr + line + "\n").slice(-4096);
            }
        }
        onStarted: root.openRouterStarted = true
        onExited: exitCode => {
            var staleExit = root.openRouterTimedOut || root.openRouterAwaitingExit;
            root.openRouterAwaitingExit = false;
            if (staleExit) {
                root.openRouterTimedOut = false;
                return;
            }
            root.openRouterExit(exitCode);
        }
    }

    Timer {
        id: watchdogGo
        interval: root.fetchTimeoutMs
        repeat: false
        onTriggered: root.timeoutFetch("opencode-go", procOpencode)
    }
    Timer {
        id: watchdogZen
        interval: root.fetchTimeoutMs
        repeat: false
        onTriggered: root.timeoutFetch("opencode-zen", procOpencodeZen)
    }
    Timer {
        id: watchdogCodex
        interval: root.fetchTimeoutMs + 4000
        repeat: false
        onTriggered: root.timeoutFetch("codex", procOpenai)
    }
    Timer {
        id: watchdogClaude
        interval: root.fetchTimeoutMs
        repeat: false
        onTriggered: root.timeoutFetch("claude", procClaude)
    }
    Timer {
        id: subscriptionsWatchdog
        interval: root.subscriptionsTimeoutMs
        repeat: false
        onTriggered: {
            root.subscriptionsTimedOut = true;
            root.subscriptionsAwaitingExit = true;
            root.subscriptionsFailure("Subscription lookup timed out. Try again.");
            procSubscriptions.running = false;
        }
    }
    Timer {
        id: openRouterWatchdog
        interval: root.fetchTimeoutMs
        repeat: false
        onTriggered: {
            var pid = Number(procOpenRouter.processId);
            root.openRouterTimedOut = true;
            root.openRouterAwaitingExit = isFinite(pid) && pid > 0;
            if (root.openRouterAwaitingExit)
                procOpenRouter.signal(9);
            else
                procOpenRouter.running = false;
            root.openRouterLoading = false;
            root.openRouterUsage = null;
            root.openRouterSourceId = "";
            root.openRouterObservedAt = "";
            root.openRouterStale = false;
            root.openRouterStatus = "OpenRouter request timed out. Try again.";
        }
    }

    function refresh(force) {
        root.startFetch("opencode-go", procOpencode, force);
        root.startFetch("opencode-zen", procOpencodeZen, force);
        root.startFetch("codex", procOpenai, force);
        root.startFetch("claude", procClaude, force);
    }

    Timer {
        interval: root.refreshIntervalMs
        running: true
        repeat: true
        onTriggered: root.refresh(false)
    }

    Timer {
        interval: 30000
        running: true
        repeat: true
        onTriggered: root.clockNow = Date.now()
    }

    Process {
        id: procAlert
        stdout: SplitParser {
            onRead: data => {
                root.alertOutput += data;
            }
        }
        onExited: exitCode => root.finishAlert(exitCode, false)
    }
    Process {
        id: procLocalStats
        stdout: SplitParser {
            splitMarker: ""
            onRead: data => {
                root.localStatsBuffer = (root.localStatsBuffer + data).slice(0, 32769);
            }
        }
        stderr: SplitParser {
            onRead: data => {
                root.localStatsStderr = (root.localStatsStderr + String(data || "")).slice(-4096);
            }
        }
        onStarted: root.localStatsStarted = true
        onExited: exitCode => {
            root.localStatsAwaitingExit = false;
            root.finishLocalStats(exitCode, false);
        }
    }
    Timer {
        id: localStatsWatchdog
        interval: root.localStatsTimeoutMs
        repeat: false
        onTriggered: root.timeoutLocalStats()
    }
    Connections {
        target: root
        function onInteractionActiveChanged() {
            root.ensureLocalStats();
        }
        function onActiveTabChanged() {
            root.ensureLocalStats();
        }
        function onLocalStatsEnabledChanged() {
            root.ensureLocalStats();
        }
    }
    Timer {
        id: alertWatchdog
        interval: root.alertTimeoutMs
        repeat: false
        onTriggered: {
            var pid = Number(procAlert.processId);
            if (isFinite(pid) && pid > 0) {
                root.alertTimedOut = true;
                procAlert.signal(9);
                alertWatchdog.interval = 3000;
                alertWatchdog.restart();
            } else {
                procAlert.running = false;
                root.finishAlert(-1, true);
            }
        }
    }

    Component.onCompleted: {
        root.refresh(false);
    }

    // === Bar pill (horizontal) ===
    horizontalBarPill: Component {
        Item {
            id: horizontalPillWrapper
            readonly property var containingPill: root.findContainingPill(horizontalPillWrapper)
            readonly property bool pillHovered: containingPill ? containingPill.isMouseHovered : false
            implicitWidth: horizontalPillContent.implicitWidth
            implicitHeight: horizontalPillContent.implicitHeight
            width: implicitWidth
            height: implicitHeight
            onPillHoveredChanged: pillHovered ? horizontalBarTooltipHost.schedule() : horizontalBarTooltipHost.dismiss()
            Component.onCompleted: {
                if (horizontalPillWrapper.pillHovered)
                    horizontalBarTooltipHost.schedule();
            }

            Row {
                id: horizontalPillContent
                spacing: Theme.spacingXS

                Repeater {
                    model: root.displayedBarProviders

                    Row {
                        id: barProviderDelegate
                        required property var modelData
                        required property int index
                        spacing: Theme.spacingS
                        anchors.verticalCenter: parent.verticalCenter

                        Rectangle {
                            visible: barProviderDelegate.index > 0
                            width: 1
                            height: Theme.iconSizeSmall
                            radius: Theme.spacingXXS
                            color: Theme.outline
                            opacity: 0.45
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        ProviderMark {
                            id: barProviderLogo
                            iconSource: root.providerLogoPath(barProviderDelegate.modelData.provider)
                            markSize: Theme.iconSizeSmall
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            text: barProviderDelegate.modelData.provider === "codex-aggregate" ? "Codex" : barProviderDelegate.modelData.provider === "codex" ? (barProviderDelegate.modelData.accountLabel ? root.sourceName(barProviderDelegate.modelData).replace(/^Codex · /, "") : "Codex") : barProviderDelegate.modelData.origin === "cliproxyapi" ? root.sourceName(barProviderDelegate.modelData) : barProviderDelegate.modelData.provider === "opencode-zen" ? "Zen" : barProviderDelegate.modelData.provider === "opencode-go" ? "Go" : root.formatProviderName(barProviderDelegate.modelData.provider)
                            visible: root.showBarLabels
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: Theme.surfaceText
                            anchors.verticalCenter: parent.verticalCenter
                        }

                        StyledText {
                            objectName: barProviderDelegate.modelData.provider === "codex-aggregate" ? "codexAggregatePill" : ""
                            text: {
                                if (barProviderDelegate.modelData.provider === "codex-aggregate")
                                    return root.codexAggregateText();
                                var window = root.sourceUsageWindow(barProviderDelegate.modelData);
                                return window ? Math.round(root.displayPercent(window)) + "%" : root.barProviderText(barProviderDelegate.modelData);
                            }
                            font.pixelSize: Theme.fontSizeSmall
                            font.weight: Font.Medium
                            color: root.sourceUsageWindow(barProviderDelegate.modelData) ? root.getUsageColor(root.sourceUsageWindow(barProviderDelegate.modelData).usedPercent) : Theme.surfaceText
                            anchors.verticalCenter: parent.verticalCenter
                        }
                    }
                }

                StyledText {
                    visible: root.barSources.length > 0 && root.barProviders.length === 0
                    text: {
                        if (root.isLoading && root.providers.length === 0)
                            return "...";
                        if (root.hasError && root.providers.length === 0)
                            return "ERR";
                        return "";
                    }
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    color: Theme.surfaceText
                    anchors.verticalCenter: parent.verticalCenter
                }

                DankIcon {
                    visible: root.barSources.length === 0 || root.barProviders.length === 0 && !root.isLoading && !(root.hasError && root.providers.length === 0)
                    name: "monitoring"
                    size: Theme.iconSizeSmall
                    color: Theme.surfaceVariantText
                    anchors.verticalCenter: parent.verticalCenter
                }
            }

            DCommonWidgets.DTooltipHost {
                id: horizontalBarTooltipHost
                anchors.fill: parent
                target: horizontalPillWrapper
                text: root.barSources.length === 0 ? "Pin a provider card to show it in the bar" : root.barTooltipText()
                multiline: true
                enabled: !root.interactionActive
                onEnabledChanged: {
                    if (!enabled)
                        dismiss();
                    else if (horizontalPillWrapper.pillHovered)
                        schedule();
                }
                z: 2
            }
        }
    }

    // === Bar pill (vertical) ===
    verticalBarPill: Component {
        Item {
            id: verticalPillWrapper
            readonly property var containingPill: root.findContainingPill(verticalPillWrapper)
            readonly property bool pillHovered: containingPill ? containingPill.isMouseHovered : false
            implicitWidth: verticalPillContent.implicitWidth
            implicitHeight: verticalPillContent.implicitHeight
            width: implicitWidth
            height: implicitHeight
            onPillHoveredChanged: pillHovered ? verticalBarTooltipHost.schedule() : verticalBarTooltipHost.dismiss()
            Component.onCompleted: {
                if (verticalPillWrapper.pillHovered)
                    verticalBarTooltipHost.schedule();
            }

            Column {
                id: verticalPillContent
                spacing: Theme.spacingXS

                StyledText {
                    visible: root.barSources.length > 0
                    text: {
                        if (root.codexAggregateEnabled && root.displayedBarProviders.some(function (item) {
                            return item.provider === "codex-aggregate";
                        }))
                            return root.codexAggregateText();
                        var provider = root.barHighestProvider;
                        if (!provider)
                            provider = root.barProviders.find(function (p) {
                                return p && p.provider === "opencode-zen" && p.usage;
                            }) || null;
                        if (!provider)
                            return "--";
                        var window = root.sourceUsageWindow(provider);
                        return window ? Math.round(root.displayPercent(window)) + "%" : root.barProviderText(provider);
                    }
                    font.pixelSize: Theme.fontSizeSmall
                    font.weight: Font.Medium
                    objectName: root.codexAggregateEnabled && root.displayedBarProviders.some(function (item) {
                        return item.provider === "codex-aggregate";
                    }) ? "codexAggregatePill" : ""
                    color: root.barHighestProvider && root.sourceUsageWindow(root.barHighestProvider) ? root.getUsageColor(root.sourceUsageWindow(root.barHighestProvider).usedPercent) : Theme.surfaceText
                    anchors.horizontalCenter: parent.horizontalCenter
                }

                DankIcon {
                    visible: root.barSources.length === 0
                    name: "monitoring"
                    size: Theme.iconSizeSmall
                    color: Theme.surfaceVariantText
                    anchors.horizontalCenter: parent.horizontalCenter
                }
            }

            DCommonWidgets.DTooltipHost {
                id: verticalBarTooltipHost
                anchors.fill: parent
                target: verticalPillWrapper
                text: root.barSources.length === 0 ? "Pin a provider card to show it in the bar" : root.barTooltipText()
                multiline: true
                side: root.axis?.edge === "left" ? "right" : "left"
                enabled: !root.interactionActive
                onEnabledChanged: {
                    if (!enabled)
                        dismiss();
                    else if (verticalPillWrapper.pillHovered)
                        schedule();
                }
                z: 2
            }
        }
    }

    // === Popout ===
    popoutWidth: 420
    popoutHeight: 0

    popoutContent: Component {
        PopoutComponent {
            id: popup
            headerText: ""
            detailsText: ""
            showCloseButton: true

            Item {
                id: contentWrapper
                width: parent.width
                readonly property real popoutBodyBudget: popup.parentPopout && popup.parentPopout.maxBodyHeight > 0 ? Math.max(0, popup.parentPopout.maxBodyHeight - PopoutMetrics.contentPadding * 2) : popup.parentPopout && popup.parentPopout.screenHeight > 0 ? Math.max(0, popup.parentPopout.screenHeight - PopoutMetrics.contentPadding * 2) : 0
                readonly property real preferencesViewportHeight: Math.max(0, Math.min(preferencesColumn.implicitHeight + Theme.spacingM * 2, popoutBodyBudget > 0 ? popoutBodyBudget - Theme.buttonHeightXS - Theme.spacingS : preferencesColumn.implicitHeight + Theme.spacingM * 2))
                readonly property real contentHeight: Math.max(mainCol.implicitHeight, utilityMenu.visible ? providerNavigation.y + providerTabs.height + utilityMenu.height + Theme.spacingXXS : 0)
                implicitHeight: popoutBodyBudget > 0 ? Math.min(contentHeight, popoutBodyBudget) : contentHeight
                property bool preferencesExpanded: false
                property bool accountFiltersExpanded: false
                property string zenThresholdDraft: "1.00"
                property bool zenThresholdInvalid: false
                property string copiedProvider: ""
                property bool utilityMenuOpen: false
                property var collapsedAccounts: ({})
                onPreferencesExpandedChanged: if (preferencesExpanded) utilityMenuOpen = false
                Connections {
                    target: root
                    function onActiveTabChanged() { contentWrapper.utilityMenuOpen = false; }
                    function onExtraViewChanged() { contentWrapper.utilityMenuOpen = false; }
                    function onOpenRouterExpandedChanged() { contentWrapper.utilityMenuOpen = false; }
                    function onDeepSeekExpandedChanged() { contentWrapper.utilityMenuOpen = false; }
                    function onZaiExpandedChanged() { contentWrapper.utilityMenuOpen = false; }
                }

                Rectangle {
                    id: utilityMenu
                    objectName: "utilityMenu"
                    visible: contentWrapper.utilityMenuOpen && !contentWrapper.preferencesExpanded
                    anchors.right: parent.right
                    y: Math.min(providerNavigation.y + providerTabs.height + Theme.spacingXXS, Math.max(0, contentWrapper.height - height))
                    z: 10
                    width: 148
                    height: utilityItems.implicitHeight + 2 * Theme.spacingXXS
                    radius: Theme.cornerRadius
                    color: Theme.surfaceContainerHigh
                    border.color: Theme.outline
                    Column {
                        id: utilityItems
                        x: Theme.spacingXXS
                        y: Theme.spacingXXS
                        width: parent.width - 2 * Theme.spacingXXS
                        spacing: Theme.spacingXXS
                        Repeater {
                            id: utilityViewRepeater
                            model: [{"id":"subscriptions", "label":"Subscriptions"}, {"id":"history", "label":"History"}, {"id":"reminders", "label":"Reminders"}]
                            StyledButton {
                                required property var modelData
                                objectName: modelData.id + "ViewToggle"
                                width: utilityItems.width
                                height: Theme.buttonHeightXS
                                radius: Theme.cornerRadius
                                color: root.extraView === modelData.id ? Theme.surfaceContainerHighest : "transparent"
                                Accessible.name: modelData.label
                                onClicked: {
                                    root.selectExtraView(modelData.id);
                                    contentWrapper.utilityMenuOpen = false;
                                    utilityMenuToggle.forceActiveFocus();
                                }
                                Keys.onEscapePressed: {
                                    contentWrapper.utilityMenuOpen = false;
                                    utilityMenuToggle.forceActiveFocus();
                                }
                                StyledText {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.spacingS
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: modelData.label
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceText
                                }
                            }
                        }
                    }
                }

                function paneAvailableHeight(loader) {
                    if (contentWrapper.popoutBodyBudget <= 0)
                        return 420;
                    var index = mainCol.children.indexOf(loader);
                    var siblings = mainCol.children.slice(0, index).filter(function (child) {
                        return child.visible && child.height > 0;
                    });
                    var reserved = 0;
                    for (var i = 0; i < siblings.length; i++)
                        reserved += siblings[i].height;
                    if (siblings.length > 0)
                        reserved += siblings.length * mainCol.spacing;
                    return Math.max(0, contentWrapper.popoutBodyBudget - reserved - Theme.spacingM * 2);
                }

                Timer {
                    id: accountFocusTimer
                    interval: 80
                    repeat: false
                    onTriggered: {
                        var sourceId = root.pendingAccountFocus;
                        if (!sourceId)
                            return;
                        for (var i = 0; i < accountCardsColumn.children.length; i++) {
                            var card = accountCardsColumn.children[i];
                            if (card && card.sourceId === sourceId) {
                                accountCardsFlickable.contentY = Math.max(0, card.y - Theme.spacingS);
                                card.forceActiveFocus();
                                root.pendingAccountFocus = "";
                                return;
                            }
                        }
                        root.pendingAccountFocus = "";
                    }
                }

                function focusAccount(sourceId) {
                    if (typeof sourceId !== "string" || !sourceId)
                        return;
                    root.pendingAccountFocus = sourceId;
                    root.accountGroupFilter = "all";
                    root.setAccountAttentionFilter("all");
                    root.setCodexCompact(false);
                    accountFocusTimer.restart();
                }

                function accountCollapsed(item) {
                    var saved = root.pluginData && root.pluginData.collapsedAccounts;
                    return !!(saved && saved[root.sourceIdOf(item)]);
                }

                function toggleAccount(item) {
                    var next = Object.assign({}, root.pluginData && root.pluginData.collapsedAccounts || {});
                    var key = root.sourceIdOf(item);
                    if (next[key])
                        delete next[key];
                    else
                        next[key] = true;
                    root.savePluginSetting("collapsedAccounts", next);
                }

                function windowOptions(provider, usage) {
                    return root.availableBarWindows(provider, usage);
                }

                function compactTokens(value) {
                    var n = Number(value);
                    if (!isFinite(n) || n < 0)
                        return "";
                    if (n >= 1000000)
                        return (n / 1000000).toFixed(n >= 10000000 ? 0 : 1).replace(/\.0$/, "") + "M";
                    if (n >= 1000)
                        return (n / 1000).toFixed(n >= 100000 ? 0 : 1).replace(/\.0$/, "") + "K";
                    return String(Math.round(n));
                }

                function copyRecovery(provider) {
                    var command = root.sourceRecoveryCommand(provider);
                    if (!command || typeof DMSService === "undefined")
                        return;
                    DMSService.sendRequest("clipboard.copy", {
                        "text": command
                    }, function (response) {
                        if (!response || response.error || response.result === false || response.success === false || (response.result && typeof response.result === "object" && response.result.success === false))
                            return;
                        contentWrapper.copiedProvider = provider;
                        copiedStatusTimer.restart();
                    });
                }

                function commitZenThreshold() {
                    var draft = zenThresholdDraft.trim();
                    if (!/^(?:0|[1-9][0-9]*)(?:\.[0-9]{1,2})?$/.test(draft)) {
                        zenThresholdInvalid = true;
                        return;
                    }
                    var value = Number(draft);
                    if (!isFinite(value) || value < 0) {
                        zenThresholdInvalid = true;
                        return;
                    }
                    if (value !== Number(root.zenBalanceThreshold) && root.setZenBalanceThreshold(value) !== true) {
                        zenThresholdInvalid = true;
                        return;
                    }
                    zenThresholdInvalid = false;
                    zenThresholdDraft = value.toFixed(2);
                }
                Component.onCompleted: zenThresholdDraft = Number(root.zenBalanceThreshold).toFixed(2)

                Timer {
                    id: copiedStatusTimer
                    interval: 1800
                    repeat: false
                    onTriggered: contentWrapper.copiedProvider = ""
                }

                Column {
                    id: mainCol
                    width: parent.width
                    spacing: Theme.spacingS

                    Row {
                        width: parent.width
                        spacing: Theme.spacingXS

                        StyledRect {
                            width: parent.width - refreshButton.width - preferencesButton.width - parent.spacing * 2
                            height: Theme.buttonHeightXS
                            radius: Theme.cornerRadius
                            color: Theme.surfaceContainerHigh

                            StyledText {
                                anchors.left: parent.left
                                anchors.leftMargin: Theme.spacingS
                                anchors.verticalCenter: parent.verticalCenter
                                text: "OpenTracker"
                                font.pixelSize: Theme.fontSizeMedium
                                font.weight: Font.Medium
                                color: Theme.surfaceText
                            }
                        }

                        DankActionButton {
                            id: refreshButton
                            iconName: root.isLoading ? "progress_activity" : "refresh"
                            iconSize: Theme.iconSizeSmall
                            buttonSize: Theme.buttonHeightXS
                            iconColor: Theme.surfaceText
                            backgroundColor: Theme.surfaceContainerHigh
                            tooltipText: root.isLoading ? "Refreshing…" : "Refresh usage"
                            enabled: !root.isLoading
                            RotationAnimation on rotation {
                                from: 0
                                to: 360
                                duration: 900
                                loops: Animation.Infinite
                                running: root.isLoading
                                onRunningChanged: if (!running)
                                    refreshButton.rotation = 0
                            }
                            onClicked: root.refresh(true)
                        }

                        DankActionButton {
                            id: preferencesButton
                            iconName: contentWrapper.preferencesExpanded ? "close" : "tune"
                            iconSize: Theme.iconSizeSmall
                            buttonSize: Theme.buttonHeightXS
                            iconColor: contentWrapper.preferencesExpanded ? Theme.primary : Theme.surfaceText
                            backgroundColor: Theme.surfaceContainerHigh
                            tooltipText: contentWrapper.preferencesExpanded ? "Close preferences" : "Show preferences"
                            Accessible.name: tooltipText
                            onClicked: contentWrapper.preferencesExpanded = !contentWrapper.preferencesExpanded
                        }
                    }

                    StyledRect {
                        width: parent.width
                        visible: contentWrapper.preferencesExpanded
                        implicitHeight: visible ? contentWrapper.preferencesViewportHeight : 0
                        height: implicitHeight
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHigh

                        DCommonWidgets.DFlickable {
                            id: preferencesFlickable
                            anchors.fill: parent
                            anchors.margins: Theme.spacingM
                            clip: true
                            contentWidth: width
                            contentHeight: preferencesColumn.implicitHeight
                            showScrollBar: true
                            fadeEdges: true

                            Column {
                                id: preferencesColumn
                                width: preferencesFlickable.width
                                spacing: Theme.spacingS

                                Row {
                                    width: parent.width
                                    height: Theme.buttonHeightXS
                                    StyledText {
                                        anchors.left: parent.left
                                        anchors.verticalCenter: parent.verticalCenter
                                        text: "Preferences"
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Medium
                                        color: Theme.surfaceText
                                    }
                                    DankActionButton {
                                        anchors.right: parent.right
                                        iconName: "arrow_back"
                                        iconSize: Theme.iconSizeSmall
                                        buttonSize: Theme.buttonHeightXS
                                        iconColor: Theme.surfaceText
                                        backgroundColor: "transparent"
                                        tooltipText: "Done"
                                        Accessible.name: "Done with preferences"
                                        onClicked: contentWrapper.preferencesExpanded = false
                                    }
                                }

                                Column {
                                    width: parent.width
                                    spacing: Theme.spacingXS
                                    StyledText {
                                        text: "Usage display"
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: Font.Medium
                                        color: Theme.surfaceText
                                    }
                                    DCommonWidgets.DFilterChips {
                                        width: parent.width
                                        model: ["Used", "Remaining"]
                                        currentIndex: root.usageDisplayMode === "remaining" ? 1 : 0
                                        showCheck: false
                                        showCounts: false
                                        chipHeight: Theme.buttonHeightXS
                                        chipPadding: Theme.spacingM
                                        onSelectionChanged: index => root.setUsageDisplayMode(index === 1 ? "remaining" : "used")
                                    }
                                }

                                Column {
                                    width: parent.width
                                    spacing: Theme.spacingXS

                                    StyledText {
                                        text: "Email labels"
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: Font.Medium
                                        color: Theme.surfaceText
                                    }

                                    Flow {
                                        width: parent.width
                                        spacing: Theme.spacingS

                                        Column {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            StyledText {
                                                text: "Show"
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                            }
                                            DCommonWidgets.DFilterChips {
                                                width: parent.width
                                                model: ["Prefix", "Domain"]
                                                currentIndex: root.emailMaskMode === "domain" ? 1 : 0
                                                showCheck: false
                                                showCounts: false
                                                chipHeight: Theme.buttonHeightXS
                                                chipPadding: Theme.spacingM
                                                Accessible.name: "Email label masking"
                                                onSelectionChanged: index => root.setEmailMaskMode(index === 1 ? "domain" : "prefix")
                                            }
                                        }

                                        Column {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            StyledText {
                                                text: "Fill"
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                            }
                                            DCommonWidgets.DFilterChips {
                                                width: parent.width
                                                model: ["*", "•"]
                                                currentIndex: root.emailMaskFill === "•" ? 1 : 0
                                                showCheck: false
                                                showCounts: false
                                                chipHeight: Theme.buttonHeightXS
                                                chipPadding: Theme.spacingM
                                                Accessible.name: "Email mask fill character"
                                                onSelectionChanged: index => root.setEmailMaskFill(index === 1 ? "•" : "*")
                                            }
                                        }

                                        Column {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            StyledText {
                                                text: "Length"
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                            }
                                            DCommonWidgets.DFilterChips {
                                                width: parent.width
                                                model: ["1", "2", "3"]
                                                currentIndex: root.emailMaskCount - 1
                                                showCheck: false
                                                showCounts: false
                                                chipHeight: Theme.buttonHeightXS
                                                chipPadding: Theme.spacingM
                                                Accessible.name: "Email mask length"
                                                onSelectionChanged: index => root.setEmailMaskCount(index + 1)
                                            }
                                        }
                                    }

                                    StyledText {
                                        width: parent.width
                                        text: root.emailMaskMode === "domain" ? "Domain only. Example: " + root.emailMaskFill.repeat(root.emailMaskCount) + "@example.com" : "First 2 characters of name and domain. Example: al" + root.emailMaskFill.repeat(root.emailMaskCount) + "@ex" + root.emailMaskFill.repeat(root.emailMaskCount)
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                        wrapMode: Text.WordWrap
                                        Accessible.name: text
                                    }
                                }

                                DCommonWidgets.DToggle {
                                    width: parent.width
                                    checked: root.notificationsEnabled
                                    text: "Notifications"
                                    description: "Alerts at 80% and 95% usage"
                                    descriptionColor: Theme.surfaceVariantText
                                    Accessible.name: "Usage notifications"
                                    onToggled: value => root.setNotificationsEnabled(value)
                                }

                                DCommonWidgets.DToggle {
                                    width: parent.width
                                    checked: root.showBarLabels
                                    text: "Show labels in bar"
                                    description: "When off, only icons and values are shown"
                                    descriptionColor: Theme.surfaceVariantText
                                    Accessible.name: "Show labels in bar"
                                    onToggled: value => root.setShowBarLabels(value)
                                }

                                DCommonWidgets.DToggle {
                                    width: parent.width
                                    objectName: "codexAggregateToggle"
                                    checked: root.codexAggregateEnabled
                                    text: "Aggregate Codex bar item"
                                    description: "Replace Codex bar pins with ready, exhausted, stale, and unknown counts. Does not switch accounts."
                                    descriptionColor: Theme.surfaceVariantText
                                    Accessible.name: "Aggregate Codex bar item"
                                    onToggled: value => root.setCodexAggregateEnabled(value)
                                }

                                DCommonWidgets.DToggle {
                                    width: parent.width
                                    checked: root.localStatsEnabled
                                    text: "Local OpenCode stats"
                                    description: "Show today's token and session totals"
                                    descriptionColor: Theme.surfaceVariantText
                                    Accessible.name: "Local OpenCode stats"
                                    onToggled: value => {
                                        root.setLocalStatsEnabled(value);
                                        if (value && root.activeTab === "opencode")
                                            root.ensureLocalStats();
                                    }
                                }

                                Column {
                                    width: parent.width
                                    spacing: Theme.spacingXS
                                    StyledText {
                                        text: "Zen low-balance alert ($)"
                                        font.pixelSize: Theme.fontSizeSmall
                                        font.weight: Font.Medium
                                        color: Theme.surfaceText
                                    }
                                    DCommonWidgets.DTextField {
                                        id: zenThresholdField
                                        width: parent.width
                                        controlHeight: Theme.buttonHeightXS
                                        text: contentWrapper.zenThresholdDraft
                                        labelText: "USD"
                                        placeholderText: "1.00"
                                        isError: contentWrapper.zenThresholdInvalid
                                        supportingText: contentWrapper.zenThresholdInvalid ? "Enter a nonnegative amount with up to 2 decimals." : ""
                                        validator: DoubleValidator {
                                            bottom: 0
                                            decimals: 2
                                            notation: DoubleValidator.StandardNotation
                                            locale: "C"
                                        }
                                        onTextEdited: {
                                            contentWrapper.zenThresholdDraft = zenThresholdField.text;
                                            contentWrapper.zenThresholdInvalid = false;
                                        }
                                        onEditingFinished: contentWrapper.commitZenThreshold()
                                        onFocusStateChanged: hasFocus => {
                                            if (hasFocus) {
                                                var fieldTop = zenThresholdField.mapToItem(preferencesFlickable.contentItem, 0, 0).y;
                                                preferencesFlickable.revealRange(fieldTop, fieldTop + zenThresholdField.height);
                                            } else {
                                                contentWrapper.commitZenThreshold();
                                            }
                                        }
                                        Accessible.name: "Zen low-balance threshold in dollars"
                                    }
                                }
                            }
                        }
                    }

                    Item {
                        id: providerNavigation
                        width: parent.width
                        height: providerTabs.height + providerTabScrollIndicator.height
                        visible: !contentWrapper.preferencesExpanded
                    Flickable {
                        id: providerTabs
                        visible: !contentWrapper.preferencesExpanded
                        width: parent.width - utilityMenuToggle.width - Theme.spacingXS
                        height: providerTabRow.implicitHeight + 4
                        contentWidth: providerTabRow.implicitWidth
                        contentHeight: height
                        clip: true
                        boundsBehavior: Flickable.StopAtBounds
                        flickableDirection: Flickable.HorizontalFlick
                        onContentXChanged: {
                            var maximum = Math.max(0, contentWidth - width);
                            if (contentX < 0 || contentX > maximum)
                                contentX = Math.max(0, Math.min(contentX, maximum));
                        }
                        onMovementEnded: contentX = Math.max(0, Math.min(contentX, Math.max(0, contentWidth - width)))
                        maximumFlickVelocity: 1800

                        function ensureTabVisible(item) {
                            var left = item.x;
                            var right = left + item.width;
                            if (left < contentX)
                                contentX = left;
                            else if (right > contentX + width)
                                contentX = right - width;
                            contentX = Math.max(0, Math.min(contentX, Math.max(0, contentWidth - width)));
                        }

                        function setScrollFraction(fraction) {
                            var maximum = Math.max(0, contentWidth - width);
                            var boundedFraction = Math.max(0, Math.min(1, fraction));
                            contentX = maximum * boundedFraction;
                        }

                        WheelHandler {
                            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                            onWheel: event => {
                                var delta = event.angleDelta.x !== 0 ? event.angleDelta.x : event.angleDelta.y;
                                providerTabs.contentX = Math.max(0, Math.min(providerTabs.contentX - delta, providerTabs.contentWidth - providerTabs.width));
                                event.accepted = true;
                            }
                        }

                        Row {
                            id: providerTabRow
                            spacing: Theme.spacingXS

                            Repeater {
                                model: [
                                    {
                                        "id": "opencode",
                                        "text": "Opencode",
                                        "logo": "opencode-go"
                                    },
                                    {
                                        "id": "openai",
                                        "text": "Codex",
                                        "logo": "codex"
                                    },
                                    {
                                        "id": "claude",
                                        "text": "Claude",
                                        "logo": "claude"
                                    }
                                ]

                                StyledButton {
                                    id: tabDelegate
                                    required property var modelData
                                    property bool isActive: !root.standaloneViewActive && root.activeTab === tabDelegate.modelData.id
                                    height: Theme.buttonHeightXS
                                    width: tabLabel.implicitWidth + Theme.iconSizeSmall + Theme.spacingXS * 3
                                    color: isActive ? Theme.surfaceContainerHigh : "transparent"
                                    radius: Theme.cornerRadius
                                    Accessible.role: Accessible.PageTab
                                    Accessible.name: tabDelegate.modelData.text
                                    Accessible.selected: isActive
                                    onActiveFocusChanged: if (activeFocus)
                                        providerTabs.ensureTabVisible(tabDelegate)
                                    onIsActiveChanged: if (isActive)
                                        providerTabs.ensureTabVisible(tabDelegate)
                                    onClicked: {
                                        root.openRouterExpanded = false;
                                        root.zaiExpanded = false;
                                        root.deepSeekExpanded = false;
                                        root.extraView = "";
                                        root.activeTab = tabDelegate.modelData.id;
                                        root.errorMessage = root.currentError();
                                        if (root.activeTab === "opencode" && root.localStatsEnabled)
                                            root.ensureLocalStats();
                                    }

                                    StateLayer {
                                        control: parent
                                        stateColor: Theme.surfaceText
                                        transitionDuration: 150
                                    }

                                    Row {
                                        anchors.centerIn: parent
                                        spacing: Theme.spacingXS

                                        ProviderMark {
                                            iconSource: root.providerLogoPath(tabDelegate.modelData.logo)
                                            markSize: Theme.iconSizeSmall
                                            anchors.verticalCenter: parent.verticalCenter
                                        }

                                        StyledText {
                                            id: tabLabel
                                            text: tabDelegate.modelData.text
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                }
                            }
                            StyledButton {
                                id: openRouterTab
                                width: openRouterTabLabel.implicitWidth + Theme.iconSizeSmall + Theme.spacingXS * 3
                                height: Theme.buttonHeightXS
                                color: root.openRouterExpanded ? Theme.surfaceContainerHigh : "transparent"
                                radius: Theme.cornerRadius
                                objectName: "openRouterToggle"
                                Accessible.role: Accessible.PageTab
                                Accessible.selected: root.openRouterExpanded
                                onActiveFocusChanged: if (activeFocus)
                                    providerTabs.ensureTabVisible(openRouterTab)
                                onColorChanged: if (root.openRouterExpanded)
                                    providerTabs.ensureTabVisible(openRouterTab)
                                Accessible.name: "OpenRouter spending"
                                onClicked: root.selectLegacyView("openrouter")
                                ProviderMark {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.spacingXS
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconSource: root.providerLogoPath("openrouter")
                                    markSize: Theme.iconSizeSmall
                                }
                                StyledText {
                                    id: openRouterTabLabel
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.iconSizeSmall + Theme.spacingXS * 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "OpenRouter"
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.Medium
                                    color: Theme.surfaceText
                                }
                            }
                            StyledButton {
                                id: zaiTab
                                objectName: "zaiToggle"
                                width: zaiTabLabel.implicitWidth + Theme.iconSizeSmall + Theme.spacingXS * 3
                                height: Theme.buttonHeightXS
                                color: root.zaiExpanded ? Theme.surfaceContainerHigh : "transparent"
                                radius: Theme.cornerRadius
                                Accessible.role: Accessible.PageTab
                                Accessible.selected: root.zaiExpanded
                                onActiveFocusChanged: if (activeFocus)
                                    providerTabs.ensureTabVisible(zaiTab)
                                onColorChanged: if (root.zaiExpanded)
                                    providerTabs.ensureTabVisible(zaiTab)
                                Accessible.name: "Z.ai usage"
                                onClicked: root.selectLegacyView("zai")
                                ProviderMark {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.spacingXS
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconSource: root.providerLogoPath("zai")
                                    markSize: Theme.iconSizeSmall
                                }
                                StyledText {
                                    id: zaiTabLabel
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.iconSizeSmall + Theme.spacingXS * 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "Z.ai"
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.Medium
                                    color: Theme.surfaceText
                                }
                            }
                            StyledButton {
                                id: deepSeekTab
                                objectName: "deepSeekToggle"
                                width: deepSeekTabLabel.implicitWidth + Theme.iconSizeSmall + Theme.spacingXS * 3
                                height: Theme.buttonHeightXS
                                color: root.deepSeekExpanded ? Theme.surfaceContainerHigh : "transparent"
                                radius: Theme.cornerRadius
                                Accessible.role: Accessible.PageTab
                                Accessible.selected: root.deepSeekExpanded
                                onActiveFocusChanged: if (activeFocus)
                                    providerTabs.ensureTabVisible(deepSeekTab)
                                onColorChanged: if (root.deepSeekExpanded)
                                    providerTabs.ensureTabVisible(deepSeekTab)
                                Accessible.name: "DeepSeek usage"
                                onClicked: root.selectLegacyView("deepseek")
                                ProviderMark {
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.spacingXS
                                    anchors.verticalCenter: parent.verticalCenter
                                    iconSource: root.providerLogoPath("deepseek")
                                    markSize: Theme.iconSizeSmall
                                }
                                StyledText {
                                    id: deepSeekTabLabel
                                    anchors.left: parent.left
                                    anchors.leftMargin: Theme.iconSizeSmall + Theme.spacingXS * 2
                                    anchors.verticalCenter: parent.verticalCenter
                                    text: "DeepSeek"
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.Medium
                                    color: Theme.surfaceText
                                }
                            }
                            Repeater {
                                model: [
                                    {
                                        "id": "copilot",
                                        "label": "Copilot",
                                        "logo": "copilot"
                                    },
                                    {
                                        "id": "kimi",
                                        "label": "Kimi",
                                        "logo": "kimi"
                                    },
                                    {
                                        "id": "cursor",
                                        "label": "Cursor",
                                        "logo": "cursor"
                                    },
                                    {
                                        "id": "antigravity",
                                        "label": "Antigravity",
                                        "logo": "antigravity"
                                    },
                                ]
                                StyledButton {
                                    id: extraViewTabDelegate
                                    required property var modelData
                                    property bool isActive: root.extraView === modelData.id
                                    objectName: modelData.id + "ViewToggle"
                                    width: extraViewLabel.implicitWidth + (modelData.logo ? Theme.iconSizeSmall + Theme.spacingXS : 0) + Theme.spacingXS * 3
                                    height: Theme.buttonHeightXS
                                    color: root.extraView === modelData.id ? Theme.surfaceContainerHigh : "transparent"
                                    radius: Theme.cornerRadius
                                    Accessible.role: Accessible.PageTab
                                    Accessible.name: modelData.label
                                    Accessible.selected: isActive
                                    onActiveFocusChanged: if (activeFocus)
                                        providerTabs.ensureTabVisible(extraViewTabDelegate)
                                    onIsActiveChanged: if (isActive)
                                        providerTabs.ensureTabVisible(extraViewTabDelegate)
                                    onClicked: root.selectExtraView(modelData.id)
                                    Row {
                                        anchors.centerIn: parent
                                        spacing: Theme.spacingXS
                                        ProviderMark {
                                            visible: !!modelData.logo
                                            width: visible ? Theme.iconSizeSmall : 0
                                            height: Theme.iconSizeSmall
                                            iconSource: root.providerLogoPath(modelData.logo)
                                            markSize: Theme.iconSizeSmall
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        StyledText {
                                            id: extraViewLabel
                                            text: modelData.label
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                    }
                                }
                            }
                        }
                    }
                    StyledButton {
                        id: utilityMenuToggle
                        objectName: "utilityMenuToggle"
                        visible: !contentWrapper.preferencesExpanded
                        width: Theme.buttonHeightXS
                        height: Theme.buttonHeightXS
                        anchors.right: parent.right
                        y: 0
                        z: 2
                        radius: Theme.cornerRadius
                        color: contentWrapper.utilityMenuOpen || ["subscriptions", "history", "reminders"].indexOf(root.extraView) >= 0 ? Theme.surfaceContainerHigh : "transparent"
                        Accessible.name: "More views"
                        Accessible.role: Accessible.Button
                        onClicked: {
                            contentWrapper.utilityMenuOpen = !contentWrapper.utilityMenuOpen;
                            if (contentWrapper.utilityMenuOpen) {
                                const first = utilityViewRepeater.itemAt(0);
                                if (first)
                                    first.forceActiveFocus();
                            }
                        }
                        Keys.onEscapePressed: contentWrapper.utilityMenuOpen = false
                        StyledText {
                            anchors.centerIn: parent
                            text: "⋯"
                            font.pixelSize: Theme.fontSizeLarge
                            color: Theme.surfaceText
                        }
                    }
                    Item {
                        id: providerTabScrollIndicator
                        y: providerTabs.height
                        width: providerTabs.width
                        height: providerTabs.contentWidth > providerTabs.width ? 8 : 0
                        visible: height > 0
                        Rectangle {
                            anchors.verticalCenter: parent.verticalCenter
                            width: parent.width
                            height: 2
                            radius: 1
                            color: Theme.outline
                            opacity: 0.35
                        }
                        Rectangle {
                            readonly property real maximum: Math.max(0, providerTabs.contentWidth - providerTabs.width)
                            width: Math.max(20, parent.width * providerTabs.width / Math.max(1, providerTabs.contentWidth))
                            height: 3
                            radius: 2
                            y: (parent.height - height) / 2
                            x: maximum > 0 ? (parent.width - width) * providerTabs.contentX / maximum : 0
                            color: Theme.surfaceVariantText
                            opacity: 0.75
                        }
                        MouseArea {
                            anchors.fill: parent
                            onPressed: event => providerTabs.setScrollFraction(event.x / Math.max(1, width))
                            onPositionChanged: event => {
                                if (pressed)
                                    providerTabs.setScrollFraction(event.x / Math.max(1, width));
                            }
                        }
                    }
                    }

                    StyledRect {
                        id: partialAccountsBanner
                        width: parent.width
                        readonly property string family: root.activeTab === "openai" ? "codex" : "claude"
                        readonly property bool partialFailure: root.providerErrors[family] === "partial"
                        readonly property bool fullFailure: root.providerError(family) !== "" && !partialFailure
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.activeTab !== "opencode" && root.currentProviders().length > 0 && (partialFailure || fullFailure)
                        height: Math.max(partialMessage.implicitHeight, partialActions.implicitHeight) + Theme.spacingS * 2
                        radius: Theme.cornerRadius
                        color: Qt.rgba(Theme.warning.r, Theme.warning.g, Theme.warning.b, 0.12)
                        StyledText {
                            id: partialMessage
                            anchors.left: parent.left
                            anchors.right: partialActions.left
                            anchors.rightMargin: Theme.spacingXS
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Theme.spacingS
                            text: partialAccountsBanner.partialFailure ? "Some accounts could not be refreshed" : root.providerError(partialAccountsBanner.family) + (root.providerHint(partialAccountsBanner.family) !== "" ? "\n" + root.providerHint(partialAccountsBanner.family) : "")
                            font.pixelSize: Theme.fontSizeSmall
                            color: Theme.warning
                            wrapMode: Text.WordWrap
                        }
                        Row {
                            id: partialActions
                            anchors.right: parent.right
                            anchors.rightMargin: Theme.spacingXS
                            anchors.verticalCenter: parent.verticalCenter
                            spacing: Theme.spacingXXS
                            DankActionButton {
                                iconName: "refresh"
                                iconSize: Theme.iconSizeSmall
                                buttonSize: Theme.buttonHeightXS
                                iconColor: Theme.surfaceText
                                backgroundColor: "transparent"
                                tooltipText: "Refresh " + (root.activeTab === "openai" ? "Codex accounts" : "Claude accounts")
                                enabled: !root.fetchActive[partialAccountsBanner.family]
                                onClicked: root.refreshProvider(partialAccountsBanner.family, true)
                            }
                            DCommonWidgets.DButton {
                                text: contentWrapper.copiedProvider === "family-" + root.activeTab ? "Copied" : "Copy command"
                                iconName: contentWrapper.copiedProvider === "family-" + root.activeTab ? "check" : "content_copy"
                                onClicked: {
                                    var command = root.providerRecoveryCommand(partialAccountsBanner.family);
                                    if (command && typeof DMSService !== "undefined")
                                        DMSService.sendRequest("clipboard.copy", {
                                            "text": command
                                        }, function (response) {
                                            if (response && !response.error && response.result !== false && response.success !== false) {
                                                contentWrapper.copiedProvider = "family-" + root.activeTab;
                                                copiedStatusTimer.restart();
                                            }
                                        });
                                }
                            }
                        }
                    }

                    // Error banner
                    Column {
                        id: emptyProviderErrors
                        width: parent.width
                        spacing: Theme.spacingXS
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.currentError() !== ""

                        Repeater {
                            model: ["opencode-go", "opencode-zen", "codex", "claude"]
                            Column {
                                id: emptyErrorDelegate
                                required property string modelData
                                width: emptyProviderErrors.width
                                spacing: Theme.spacingXS
                                visible: root.providerTab(emptyErrorDelegate.modelData) === root.activeTab && root.providerError(emptyErrorDelegate.modelData) !== "" && !root.currentProviders().some(function (p) {
                                    return p && p.provider === emptyErrorDelegate.modelData;
                                })
                                StyledText {
                                    width: parent.width
                                    text: root.formatProviderName(emptyErrorDelegate.modelData) + ": " + root.providerError(emptyErrorDelegate.modelData)
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.error
                                    wrapMode: Text.WordWrap
                                }
                                StyledText {
                                    width: parent.width
                                    visible: root.providerHint(emptyErrorDelegate.modelData) !== "" && root.providerHint(emptyErrorDelegate.modelData) !== root.providerError(emptyErrorDelegate.modelData)
                                    text: root.providerHint(emptyErrorDelegate.modelData)
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                    wrapMode: Text.WordWrap
                                }
                                Row {
                                    spacing: Theme.spacingXS
                                    DankActionButton {
                                        iconName: root.fetchActive[emptyErrorDelegate.modelData] ? "progress_activity" : "refresh"
                                        iconSize: Theme.iconSizeSmall
                                        buttonSize: Theme.buttonHeightXS
                                        iconColor: Theme.surfaceText
                                        backgroundColor: "transparent"
                                        tooltipText: "Retry " + root.formatProviderName(emptyErrorDelegate.modelData)
                                        enabled: !root.fetchActive[emptyErrorDelegate.modelData]
                                        onClicked: root.refreshProvider(emptyErrorDelegate.modelData, true)
                                    }
                                    DCommonWidgets.DButton {
                                        text: contentWrapper.copiedProvider === emptyErrorDelegate.modelData ? "Copied" : "Copy command"
                                        iconName: contentWrapper.copiedProvider === emptyErrorDelegate.modelData ? "check" : "content_copy"
                                        visible: root.providerRecoveryCommand(emptyErrorDelegate.modelData) !== ""
                                        onClicked: contentWrapper.copyRecovery(emptyErrorDelegate.modelData)
                                    }
                                }
                            }
                        }
                    }

                    // Optional local summary, fetched only while the OpenCode view is opened.
                    Column {
                        width: parent.width
                        spacing: Theme.spacingXXS
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.activeTab === "opencode" && root.localStatsEnabled && (!!root.localStats || root.localStatsLoading || root.localStatsError !== "")
                        Component.onCompleted: {
                            if (root.activeTab === "opencode" && root.localStatsEnabled)
                                root.ensureLocalStats();
                        }
                        Row {
                            width: parent.width
                            spacing: Theme.spacingXS
                            StyledText {
                                id: localStatsSummary
                                width: parent.width - localStatsRefresh.width - parent.spacing
                                text: {
                                    var stats = root.localStats;
                                    if (!stats)
                                        return "";
                                    var parts = ["Today"];
                                    var tokens = contentWrapper.compactTokens(stats.totalTokens);
                                    if (tokens !== "")
                                        parts.push(tokens + " tokens");
                                    var sessions = Number(stats.sessions);
                                    if (isFinite(sessions) && sessions >= 0)
                                        parts.push(String(Math.round(sessions)) + (Math.round(sessions) === 1 ? " session" : " sessions"));
                                    return parts.length > 1 ? parts.join(" · ") : "";
                                }
                                visible: text !== ""
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceVariantText
                                anchors.verticalCenter: parent.verticalCenter
                            }
                            DankActionButton {
                                id: localStatsRefresh
                                iconName: root.localStatsLoading ? "progress_activity" : "refresh"
                                iconSize: Theme.iconSizeSmall
                                buttonSize: Theme.buttonHeightXS
                                iconColor: Theme.surfaceText
                                backgroundColor: "transparent"
                                tooltipText: root.localStatsLoading ? "Updating local stats" : "Refresh local stats"
                                enabled: !root.localStatsLoading
                                onClicked: root.refreshLocalStats(true)
                            }
                        }
                        Row {
                            width: parent.width
                            spacing: Theme.spacingXS
                            visible: root.localStatsLoading || root.localStatsError !== ""
                            StyledText {
                                width: parent.width
                                visible: root.localStatsLoading || root.localStatsError !== ""
                                text: root.localStatsLoading ? "Updating local stats…" : root.localStatsError
                                font.pixelSize: Theme.fontSizeSmall
                                color: root.localStatsLoading ? Theme.surfaceVariantText : Theme.warning
                                wrapMode: Text.WordWrap
                                anchors.verticalCenter: parent.verticalCenter
                            }
                        }
                    }

                    StyledRect {
                        width: parent.width
                        height: errCol.implicitHeight + Theme.spacingM * 2
                        radius: Theme.cornerRadius
                        color: Qt.rgba(Theme.error.r, Theme.error.g, Theme.error.b, 0.15)
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.currentError() !== "" && root.currentProviders().length === 0 && !(root.activeTab === "opencode" && (root.providerError("opencode-go") !== "" || root.providerError("opencode-zen") !== "")) && !(root.activeTab === "openai" && root.providerError("codex") !== "") && !(root.activeTab === "claude" && root.providerError("claude") !== "")

                        Column {
                            id: errCol
                            anchors.fill: parent
                            anchors.margins: Theme.spacingM
                            spacing: Theme.spacingXS

                            Row {
                                spacing: Theme.spacingS
                                DankIcon {
                                    name: "error"
                                    size: Theme.iconSizeMedium
                                    color: Theme.error
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                StyledText {
                                    text: root.currentError()
                                    font.pixelSize: Theme.fontSizeMedium
                                    color: Theme.error
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                    }

                    // Loading
                    StyledText {
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.isLoading && root.currentProviders().length === 0
                        text: "Fetching usage data..."
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.surfaceVariantText
                        width: parent.width
                        horizontalAlignment: Text.AlignHCenter
                    }

                    DCommonWidgets.DFlickable {
                        id: openRouterFlickable
                        objectName: "openRouterFlickable"
                        width: parent.width
                        visible: !contentWrapper.preferencesExpanded && root.openRouterExpanded && !root.zaiExpanded && !root.deepSeekExpanded
                        height: visible ? Math.min(openRouterContent.implicitHeight, Math.max(100, Math.min(240, contentWrapper.popoutBodyBudget > 0 ? contentWrapper.popoutBodyBudget - 120 : 240))) : 0
                        contentWidth: width
                        contentHeight: openRouterContent.implicitHeight
                        clip: true
                        showScrollBar: contentHeight > height
                        fadeEdges: contentHeight > height
                        Column {
                            id: openRouterContent
                            width: openRouterFlickable.width
                            spacing: Theme.spacingXS
                            StyledRect {
                                objectName: "openRouterCard"
                                width: parent.width
                                height: openRouterInfo.implicitHeight + Theme.spacingM * 2
                                radius: Theme.cornerRadius
                                color: Theme.surfaceContainerHigh
                                Column {
                                    id: openRouterInfo
                                    anchors.left: parent.left
                                    anchors.right: parent.right
                                    anchors.top: parent.top
                                    anchors.margins: Theme.spacingM
                                    spacing: Theme.spacingS
                                    Row {
                                        width: parent.width
                                        spacing: Theme.spacingS
                                        ProviderMark {
                                            objectName: "providerHeaderLogo"
                                            iconSource: root.providerLogoPath("openrouter")
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        StyledText {
                                            text: "OpenRouter"
                                            font.pixelSize: Theme.fontSizeMedium
                                            font.weight: Font.Medium
                                            color: Theme.surfaceText
                                            anchors.verticalCenter: parent.verticalCenter
                                        }
                                        DankActionButton {
                                            id: openRouterRefresh
                                            objectName: "openRouterRefresh"
                                            iconName: "refresh"
                                            iconSize: Theme.iconSizeSmall
                                            buttonSize: Theme.buttonHeightXS
                                            enabled: !root.openRouterLoading
                                            iconColor: root.openRouterLoading ? Theme.surfaceVariantText : Theme.surfaceText
                                            backgroundColor: "transparent"
                                            tooltipText: root.openRouterLoading ? "Refreshing OpenRouter usage" : "Refresh OpenRouter usage"
                                            Accessible.name: tooltipText
                                            onClicked: root.fetchOpenRouter()
                                        }
                                    }
                                    StyledText {
                                        width: parent.width
                                        visible: root.openRouterStatus !== ""
                                        text: root.openRouterStatus
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: root.openRouterLoading ? Theme.surfaceVariantText : Theme.warning
                                        wrapMode: Text.WordWrap
                                    }
                        Repeater {
                            model: root.openRouterUsage ? [root.openRouterUsage] : []
                            Column {
                                required property var modelData
                                readonly property var usageData: modelData
                                width: parent.width
                                spacing: Theme.spacingXXS
                                Row {
                                    width: parent.width
                                    visible: typeof modelData.spendUsd === "number"
                                    spacing: Theme.spacingS
                                    StyledText {
                                        text: "Total usage"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                    }
                                    StyledText {
                                        text: root.openRouterAmount(modelData.spendUsd)
                                        font.pixelSize: Theme.fontSizeMedium
                                        font.weight: Font.Medium
                                        color: Theme.surfaceText
                                    }
                                }
                                Rectangle {
                                    width: parent.width
                                    height: 1
                                    color: Theme.surfaceVariantText
                                    opacity: 0.18
                                    visible: typeof modelData.spendUsd === "number"
                                }
                                Repeater {
                                    model: [
                                        { label: "Today", key: "dailySpendUsd" },
                                        { label: "This week", key: "weeklySpendUsd" },
                                        { label: "This month", key: "monthlySpendUsd" }
                                    ]
                                    Row {
                                        required property var modelData
                                        width: parent.width
                                        visible: typeof usageData[modelData.key] === "number"
                                        StyledText {
                                            width: parent.width * 0.58
                                            text: modelData.label
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                        }
                                        StyledText {
                                            width: parent.width * 0.42
                                            text: root.openRouterAmount(usageData[modelData.key])
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceText
                                            horizontalAlignment: Text.AlignRight
                                        }
                                    }
                                }
                                Rectangle {
                                    width: parent.width
                                    height: 1
                                    color: Theme.surfaceVariantText
                                    opacity: 0.18
                                    visible: typeof modelData.limitUsd === "number" || typeof modelData.remainingUsd === "number" || modelData.hasLimit === false
                                }
                                Row {
                                    width: parent.width
                                    visible: typeof modelData.limitUsd === "number"
                                    StyledText {
                                        width: parent.width * 0.58
                                        text: "Limit"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                    }
                                    StyledText {
                                        width: parent.width * 0.42
                                        text: root.openRouterAmount(modelData.limitUsd)
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }
                                Row {
                                    width: parent.width
                                    visible: typeof modelData.remainingUsd === "number"
                                    StyledText {
                                        width: parent.width * 0.58
                                        text: "Remaining"
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceVariantText
                                    }
                                    StyledText {
                                        width: parent.width * 0.42
                                        text: root.openRouterAmount(modelData.remainingUsd)
                                        font.pixelSize: Theme.fontSizeSmall
                                        color: Theme.surfaceText
                                        horizontalAlignment: Text.AlignRight
                                    }
                                }
                                StyledText {
                                    visible: modelData.hasLimit === false
                                    text: "No spending cap"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                }
                                StyledText {
                                    visible: typeof modelData.limitReset === "string" && modelData.limitReset !== ""
                                    text: "Limit resets " + modelData.limitReset
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                }
                                StyledText {
                                    visible: typeof modelData.includesByok === "boolean"
                                    text: modelData.includesByok ? "Limit includes BYOK spending" : "Limit excludes BYOK spending"
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: Theme.surfaceVariantText
                                }
                                StyledText {
                                    visible: root.openRouterObservedAt !== ""
                                    text: (root.openRouterStale ? "Stale · " : "Updated · ") + Qt.formatDateTime(new Date(root.openRouterObservedAt), "hh:mm")
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: root.openRouterStale ? Theme.warning : Theme.surfaceVariantText
                                }
                            }
                        }
                    }
                            }
                        }
                    }
                    Loader {
                        id: zaiPaneLoader
                        objectName: "zaiPaneLoader"
                        width: parent.width
                        active: root.zaiExpanded || status === Loader.Ready
                        source: Qt.resolvedUrl("ZaiPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.zaiExpanded
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "zaiPane";
                            item.providerMarkComponent = zaiProviderMark;
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(zaiPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return zaiPaneLoader.visible;
                            });
                        }
                    }
                    Loader {
                        id: deepSeekPaneLoader
                        objectName: "deepSeekPaneLoader"
                        width: parent.width
                        active: root.deepSeekExpanded || status === Loader.Ready
                        source: Qt.resolvedUrl("DeepSeekPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.deepSeekExpanded
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "deepSeekPane";
                            item.providerMarkComponent = deepSeekProviderMark;
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(deepSeekPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return deepSeekPaneLoader.visible;
                            });
                        }
                    }
                    Loader {
                        id: copilotPaneLoader
                        objectName: "copilotPaneLoader"
                        width: parent.width
                        active: root.extraView === "copilot" || status === Loader.Ready
                        source: Qt.resolvedUrl("CopilotPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.extraView === "copilot"
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "copilotPane";
                            item.providerMarkComponent = copilotProviderMark;
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(copilotPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return copilotPaneLoader.visible;
                            });
                        }
                    }
                    Loader {
                        id: cursorPaneLoader
                        objectName: "cursorPaneLoader"
                        width: parent.width
                        active: root.extraView === "cursor" || status === Loader.Ready
                        source: Qt.resolvedUrl("CursorPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.extraView === "cursor"
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "cursorPane";
                            item.providerMarkComponent = cursorProviderMark;
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(cursorPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return cursorPaneLoader.visible;
                            });
                        }
                    }
                    Loader {
                        id: antigravityPaneLoader
                        objectName: "antigravityPaneLoader"
                        width: parent.width
                        active: root.extraView === "antigravity" || status === Loader.Ready
                        source: Qt.resolvedUrl("AntigravityPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.extraView === "antigravity"
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "antigravityPane";
                            item.providerMarkComponent = antigravityProviderMark;
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(antigravityPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return antigravityPaneLoader.visible;
                            });
                        }
                    }
                    Loader {
                        id: kimiPaneLoader
                        objectName: "kimiPaneLoader"
                        width: parent.width
                        active: root.extraView === "kimi" || status === Loader.Ready
                        source: Qt.resolvedUrl("KimiPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.extraView === "kimi"
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "kimiPane";
                            item.providerMarkComponent = kimiProviderMark;
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(kimiPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return kimiPaneLoader.visible;
                            });
                        }
                    }
                    Loader {
                        id: subscriptionsPaneLoader
                        objectName: "subscriptionsPaneLoader"
                        width: parent.width
                        active: root.extraView === "subscriptions" || status === Loader.Ready
                        source: Qt.resolvedUrl("SubscriptionsPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.extraView === "subscriptions"
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "standaloneSubscriptionsPane";
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(subscriptionsPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return subscriptionsPaneLoader.visible;
                            });
                        }
                    }
                    Loader {
                        id: reminderPaneLoader
                        objectName: "reminderPaneLoader"
                        width: parent.width
                        active: root.extraView === "reminders" || status === Loader.Ready
                        source: Qt.resolvedUrl("ReminderPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.extraView === "reminders"
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "reminderPane";
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(reminderPaneLoader);
                            });
                            item.remindersEnabled = Qt.binding(function () {
                                return root.pluginData && root.pluginData.remindersEnabled === true;
                            });
                            item.historyRecordingEnabled = Qt.binding(function () {
                                return root.pluginData && root.pluginData.historyRecordingEnabled === true;
                            });
                            item.active = Qt.binding(function () {
                                return reminderPaneLoader.visible;
                            });
                        }
                        Connections {
                            target: reminderPaneLoader.item
                            function onRemindersEnabledChangedByUser(enabled) {
                                root.savePluginSetting("remindersEnabled", enabled);
                            }
                            function onHistoryRecordingEnabledChangedByUser(enabled) {
                                root.savePluginSetting("historyRecordingEnabled", enabled);
                            }
                        }
                    }
                    Loader {
                        id: historyPaneLoader
                        objectName: "historyPaneLoader"
                        width: parent.width
                        active: root.extraView === "history" || status === Loader.Ready
                        source: Qt.resolvedUrl("HistoryPane.qml")
                        visible: !contentWrapper.preferencesExpanded && root.extraView === "history"
                        height: item ? item.implicitHeight : 0
                        onLoaded: {
                            item.objectName = "historyPane";
                            item.availableHeight = Qt.binding(function () {
                                return contentWrapper.paneAvailableHeight(historyPaneLoader);
                            });
                            item.active = Qt.binding(function () {
                                return historyPaneLoader.visible;
                            });
                        }
                    }
                    // Account cards share one bounded scroll area.
                    Column {
                        id: subscriptionsPanel
                        objectName: "subscriptionsPanel"
                        width: parent.width
                        spacing: Theme.spacingXS
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.activeTab === "openai"
                        StyledButton {
                            id: subscriptionsToggle
                            objectName: "subscriptionsToggle"
                            width: parent.width
                            height: Theme.buttonHeightXS + Theme.spacingS
                            color: Theme.surfaceContainerHigh
                            radius: Theme.cornerRadius
                            Accessible.name: "Subscriptions"
                            onClicked: root.openSubscriptions()
                            Row {
                                anchors.fill: parent
                                anchors.leftMargin: Theme.spacingS
                                anchors.rightMargin: Theme.spacingS
                                spacing: Theme.spacingXS
                                StyledText {
                                    text: root.subscriptionsExpanded ? "⌄" : "›"
                                    font.pixelSize: Theme.fontSizeLarge
                                    color: Theme.surfaceText
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                                StyledText {
                                    text: "Subscriptions"
                                    font.pixelSize: Theme.fontSizeSmall
                                    font.weight: Font.Medium
                                    color: Theme.surfaceText
                                    anchors.verticalCenter: parent.verticalCenter
                                }
                            }
                        }
                        DCommonWidgets.DFlickable {
                            id: subscriptionRowsFlickable
                            readonly property real availableRowsHeight: {
                                if (contentWrapper.popoutBodyBudget <= 0)
                                    return 180;
                                var panelIndex = mainCol.children.indexOf(subscriptionsPanel);
                                var siblings = mainCol.children.slice(0, panelIndex).filter(function (child) {
                                    return child.visible && child.height > 0;
                                });
                                var reserved = 0;
                                for (var i = 0; i < siblings.length; i++)
                                    reserved += siblings[i].height;
                                if (siblings.length > 0)
                                    reserved += siblings.length * mainCol.spacing;
                                return Math.max(0, contentWrapper.popoutBodyBudget - reserved - subscriptionsToggle.height - Theme.spacingM * 3);
                            }
                            width: parent.width
                            height: visible ? Math.min(subscriptionRowsColumn.implicitHeight, 180, availableRowsHeight) : 0
                            visible: root.subscriptionsExpanded
                            contentWidth: width
                            contentHeight: subscriptionRowsColumn.implicitHeight
                            clip: true
                            showScrollBar: contentHeight > height
                            fadeEdges: contentHeight > height
                            Column {
                                id: subscriptionRowsColumn
                                width: subscriptionRowsFlickable.width
                                spacing: Theme.spacingXS
                                StyledText {
                                    width: subscriptionRowsColumn.width
                                    visible: root.subscriptionsStatus !== ""
                                    text: root.subscriptionsStatus
                                    font.pixelSize: Theme.fontSizeSmall
                                    color: root.subscriptionsLoading ? Theme.surfaceVariantText : Theme.warning
                                    wrapMode: Text.WordWrap
                                }
                                Repeater {
                                    model: root.subscriptionsRows
                                    StyledRect {
                                        required property var modelData
                                        required property int index
                                        width: subscriptionRowsColumn.width
                                        height: subscriptionInfo.implicitHeight + Theme.spacingS * 2
                                        radius: Theme.cornerRadius
                                        color: Theme.surfaceContainerHigh
                                        Column {
                                            id: subscriptionInfo
                                            anchors.left: parent.left
                                            anchors.right: parent.right
                                            anchors.verticalCenter: parent.verticalCenter
                                            anchors.margins: Theme.spacingS
                                            spacing: Theme.spacingXXS
                                            StyledText {
                                                width: parent.width
                                                text: root.subscriptionTitle(modelData, index)
                                                font.pixelSize: Theme.fontSizeSmall
                                                font.weight: Font.Medium
                                                color: Theme.surfaceText
                                                elide: Text.ElideRight
                                            }
                                            StyledText {
                                                width: parent.width
                                                visible: modelData.billingPeriod !== ""
                                                text: modelData.billingPeriod
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                            }
                                            StyledText {
                                                width: parent.width
                                                text: root.subscriptionSemantics(modelData).dateLabel + ": " + root.subscriptionsDate(modelData.activeUntil)
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                            }
                                            StyledText {
                                                width: parent.width
                                                visible: root.subscriptionSemantics(modelData).renewalLabel !== ""
                                                text: root.subscriptionSemantics(modelData).renewalLabel
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }
                    Row {
                        width: parent.width
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.activeTab === "openai" && root.currentProviders().length > 0
                        Item {
                            width: parent.width - accountToolbarActions.width
                            height: accountToolbarActions.height
                            StyledText {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                text: "Codex"
                                font.pixelSize: Theme.fontSizeSmall
                                font.weight: Font.Medium
                                color: Theme.surfaceVariantText
                                elide: Text.ElideRight
                                width: parent.width
                            }
                        }
                        Row {
                            id: accountToolbarActions
                            spacing: Theme.spacingXS

                            DankActionButton {
                                id: codexSortButton
                                objectName: "codexAccountSort"
                                visible: root.codexCompact
                                iconName: "sort"
                                iconSize: Theme.iconSizeSmall
                                buttonSize: Theme.buttonHeightXS
                                iconColor: Theme.surfaceVariantText
                                backgroundColor: "transparent"
                                tooltipText: "Sort accounts: " + (root.codexAccountSort === "default" ? "default order" : root.codexAccountSort === "headroom" ? "session headroom" : "next reset")
                                Accessible.name: tooltipText
                                onClicked: root.setCodexAccountSort(root.codexAccountSort === "default" ? "headroom" : root.codexAccountSort === "headroom" ? "reset" : "default")
                            }
                            DankActionButton {
                                id: compactToggle
                                objectName: "codexCompactToggle"
                                iconName: root.codexCompact ? "view_agenda" : "view_compact"
                                iconSize: Theme.iconSizeSmall
                                buttonSize: Theme.buttonHeightXS
                                checkable: true
                                checked: root.codexCompact
                                iconColor: checked ? Theme.primary : Theme.surfaceVariantText
                                backgroundColor: checked ? Theme.surfaceContainerHighest : "transparent"
                                tooltipText: root.codexCompact ? "Show account cards" : "Use compact account list"
                                Accessible.name: tooltipText
                                Accessible.checkable: true
                                Accessible.checked: checked
                                onClicked: root.setCodexCompact(!root.codexCompact)
                            }
                            DankActionButton {
                                id: accountFiltersToggle
                                objectName: "accountFiltersToggle"
                                iconName: "filter_alt"
                                iconSize: Theme.iconSizeSmall
                                buttonSize: Theme.buttonHeightXS
                                checkable: true
                                checked: contentWrapper.accountFiltersExpanded
                                iconColor: checked || root.accountAttentionFilter !== "all" || root.accountGroupFilter !== "all" ? Theme.primary : Theme.surfaceVariantText
                                backgroundColor: checked ? Theme.surfaceContainerHighest : "transparent"
                                tooltipText: checked ? "Hide account filters" : "Show account filters"
                                Accessible.name: tooltipText
                                Accessible.checkable: true
                                Accessible.checked: checked
                                onClicked: contentWrapper.accountFiltersExpanded = !contentWrapper.accountFiltersExpanded
                            }
                        }
                    }
                    Row {
                        width: parent.width
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.activeTab === "openai" && contentWrapper.accountFiltersExpanded && root.currentProviders().length > 0
                        spacing: Theme.spacingXS
                        DCommonWidgets.DButton {
                            objectName: "accountAttentionFilter"
                            text: "Attention: " + root.accountAttentionFilter
                            onClicked: {
                                var filters = ["all", "fresh", "exhausted", "stale", "unknown"];
                                root.setAccountAttentionFilter(filters[(filters.indexOf(root.accountAttentionFilter) + 1) % filters.length]);
                            }
                        }
                        DCommonWidgets.DButton {
                            objectName: "accountGroupFilter"
                            text: "Group: " + root.accountGroupFilter
                            onClicked: {
                                var groups = ["all"].concat(Array.from(new Set(accountCardsFlickable.accounts.map(function (item) {
                                    return root.accountGroup(item);
                                }).filter(function (group) {
                                    return group !== "";
                                }))));
                                root.accountGroupFilter = groups[(groups.indexOf(root.accountGroupFilter) + 1) % groups.length];
                            }
                        }
                    }
                    StyledRect {
                        objectName: "codexNoMatchingAccounts"
                        width: parent.width
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.activeTab === "openai" && root.currentProviders().length > 0 && accountCardsFlickable.accounts.length === 0
                        height: visible ? noMatchingAccountsColumn.implicitHeight + Theme.spacingM * 2 : 0
                        radius: Theme.cornerRadius
                        color: Theme.surfaceContainerHigh
                        Column {
                            id: noMatchingAccountsColumn
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.verticalCenter: parent.verticalCenter
                            anchors.margins: Theme.spacingM
                            spacing: Theme.spacingXS
                            StyledText {
                                width: parent.width
                                text: "No accounts match these filters."
                                font.pixelSize: Theme.fontSizeSmall
                                color: Theme.surfaceText
                                wrapMode: Text.WordWrap
                            }
                            DCommonWidgets.DButton {
                                objectName: "codexClearFilters"
                                text: "Clear filters"
                                height: Theme.buttonHeightXS
                                onClicked: {
                                    root.setAccountAttentionFilter("all");
                                    root.accountGroupFilter = "all";
                                }
                            }
                        }
                    }
                    DCommonWidgets.DFlickable {
                        id: compactAccountsFlickable
                        objectName: "codexCompactAccounts"
                        width: parent.width
                        readonly property var accounts: root.currentProviders().filter(function (item) {
                            return root.accountMatchesFilters(item);
                        })
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.activeTab === "openai" && root.codexCompact && accounts.length > 0 && !root.subscriptionsExpanded
                        height: visible ? Math.min(compactAccountsColumn.implicitHeight, 180, Math.max(0, contentWrapper.popoutBodyBudget > 0 ? contentWrapper.popoutBodyBudget - 120 : 180)) : 0
                        contentWidth: width
                        contentHeight: compactAccountsColumn.implicitHeight
                        clip: true
                        showScrollBar: contentHeight > height
                        fadeEdges: contentHeight > height
                        Column {
                            id: compactAccountsColumn
                            width: compactAccountsFlickable.width
                            spacing: Theme.spacingXXS
                            Repeater {
                                model: root.sortCompactAccounts(compactAccountsFlickable.accounts)
                                Row {
                                    required property var modelData
                                    width: compactAccountsColumn.width
                                    height: Theme.spacingS * 2 + compactAccountRows.implicitHeight
                                    spacing: Theme.spacingXS
                                    Column {
                                        id: compactAccountRows
                                        width: parent.width - accountDetails.width - parent.spacing
                                        anchors.verticalCenter: parent.verticalCenter
                                        spacing: Theme.spacingXXS
                                        StyledText {
                                            width: parent.width
                                            text: root.sourceName(modelData) + (root.sourceUpdatedLabel(root.sourceIdOf(modelData)) ? " · " + (root.sourceIsStale(root.sourceIdOf(modelData)) ? "stale · " : "") + root.sourceUpdatedLabel(root.sourceIdOf(modelData)) : "")
                                            font.pixelSize: Theme.fontSizeSmall
                                            font.weight: Font.Medium
                                            color: root.sourceIsStale(root.sourceIdOf(modelData)) ? Theme.warning : Theme.surfaceText
                                            elide: Text.ElideRight
                                        }
                                        Row {
                                            width: parent.width
                                            spacing: Theme.spacingS
                                            Repeater {
                                                model: root.providerUsageWindows("codex", modelData && modelData.usage)
                                                Column {
                                                    required property var modelData
                                                    width: Math.max(0, (compactAccountRows.width - Theme.spacingS) / 2)
                                                    spacing: 0
                                                    StyledText {
                                                        width: parent.width
                                                        text: modelData.label + " · " + Math.max(0, Math.min(100, 100 - Number(modelData.window.usedPercent))).toFixed(0) + "% left"
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        color: Theme.surfaceText
                                                        elide: Text.ElideRight
                                                    }
                                                    StyledText {
                                                        width: parent.width
                                                        visible: typeof modelData.window.resetsAt === "string" && root.formatTimeUntil(modelData.window.resetsAt) !== ""
                                                        text: "Resets " + root.formatTimeUntil(modelData.window.resetsAt)
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        color: Theme.surfaceVariantText
                                                        elide: Text.ElideRight
                                                    }
                                                }
                                            }
                                        }
                                    }
                                    DankActionButton {
                                        id: accountDetails
                                        objectName: "codexAccountDetails"
                                        iconName: "open_in_new"
                                        iconSize: Theme.iconSizeSmall
                                        buttonSize: Theme.buttonHeightXS
                                        iconColor: Theme.surfaceVariantText
                                        backgroundColor: "transparent"
                                        tooltipText: "Open account details"
                                        Accessible.name: tooltipText
                                        onClicked: contentWrapper.focusAccount(root.sourceIdOf(modelData))
                                    }
                                }
                            }
                        }
                    }
                    DCommonWidgets.DFlickable {
                        id: accountCardsFlickable
                        readonly property var accounts: root.currentProviders().filter(function (item) {
                            return root.accountMatchesFilters(item);
                        })
                        readonly property real cardLimit: {
                            var cards = accountCardsColumn.children.filter(function (child) {
                                return child.isAccountCard === true && child.height > 0;
                            });
                            var count = Math.min(3, cards.length);
                            var height = 0;
                            for (var i = 0; i < count; i++)
                                height += cards[i].height;
                            if (count > 1)
                                height += (count - 1) * accountCardsColumn.spacing;
                            return height;
                        }
                        readonly property real availableHeight: {
                            if (contentWrapper.popoutBodyBudget <= 0)
                                return cardLimit;
                            var cardIndex = mainCol.children.indexOf(accountCardsFlickable);
                            var siblings = mainCol.children.slice(0, cardIndex).filter(function (child) {
                                return child !== contentWrapper && child.visible && child.height > 0;
                            });
                            var reserved = 0;
                            for (var i = 0; i < siblings.length; i++)
                                reserved += siblings[i].height;
                            if (siblings.length > 0)
                                reserved += siblings.length * mainCol.spacing;
                            return Math.max(0, contentWrapper.popoutBodyBudget - reserved);
                        }
                        width: parent.width
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && accounts.length > 0 && !(root.activeTab === "openai" && (root.subscriptionsExpanded || root.codexCompact))
                        height: Math.min(accountCardsColumn.implicitHeight, cardLimit, availableHeight)
                        contentWidth: width
                        contentHeight: accountCardsColumn.implicitHeight
                        clip: true
                        showScrollBar: contentHeight > height
                        fadeEdges: contentHeight > height

                        Column {
                            id: accountCardsColumn
                            width: accountCardsFlickable.width
                            spacing: Theme.spacingS

                            Repeater {
                                model: accountCardsFlickable.accounts

                                StyledRect {
                                    id: providerCardDelegate
                                    readonly property bool isAccountCard: true
                                    readonly property string sourceId: root.sourceIdOf(modelData)
                                    focus: root.pendingAccountFocus === sourceId
                                    required property var modelData
                                    required property int index
                                    readonly property bool collapsed: contentWrapper.accountCollapsed(modelData)
                                    property bool aliasEditing: false
                                    property bool groupEditing: false
                                    property string aliasStatus: ""
                                    property string groupStatus: ""

                                    function saveAlias() {
                                        var ok = root.saveAccountAlias(modelData.sourceId, accountAliasField.text);
                                        aliasStatus = ok ? "" : "Use a short name without email, markup, or token-like text.";
                                        if (ok)
                                            aliasEditing = false;
                                    }

                                    function saveGroup() {
                                        var ok = root.setAccountGroup(modelData, accountGroupField.text);
                                        groupStatus = ok ? "" : "Use a group name under 33 characters without markup.";
                                        if (ok)
                                            groupEditing = false;
                                    }

                                    function cancelGroup() {
                                        groupStatus = "";
                                        groupEditing = false;
                                    }

                                    visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive
                                    width: mainCol.width
                                    height: providerCol.implicitHeight + Theme.spacingM * 2
                                    radius: Theme.cornerRadius
                                    color: Theme.surfaceContainerHigh

                                    Column {
                                        id: providerCol
                                        anchors.left: parent.left
                                        anchors.right: parent.right
                                        anchors.top: parent.top
                                        anchors.margins: Theme.spacingM
                                        spacing: Theme.spacingS

                                        // Provider name + login
                                        Row {
                                            width: parent.width
                                            spacing: Theme.spacingS

                                            DankActionButton {
                                                id: collapseAccountButton
                                                iconName: providerCardDelegate.collapsed ? "expand_more" : "expand_less"
                                                iconSize: Theme.iconSizeSmall
                                                buttonSize: Theme.buttonHeightXS
                                                iconColor: Theme.surfaceText
                                                backgroundColor: "transparent"
                                                tooltipText: providerCardDelegate.collapsed ? "Expand account" : "Collapse account"
                                                Accessible.name: tooltipText
                                                onClicked: contentWrapper.toggleAccount(providerCardDelegate.modelData)
                                            }

                                            ProviderMark {
                                                markSize: Theme.iconSizeMedium
                                                iconSource: root.providerLogoPath(providerCardDelegate.modelData.provider)
                                                anchors.verticalCenter: parent.verticalCenter
                                            }

                                            Item {
                                                width: Math.max(0, parent.width - Theme.iconSizeMedium - collapseAccountButton.width - pinButton.width - providerRefreshButton.width - Theme.spacingS * 4)
                                                height: Math.max(providerName.implicitHeight, providerPlan.implicitHeight)
                                                anchors.verticalCenter: parent.verticalCenter

                                                StyledText {
                                                    id: providerName
                                                    anchors.left: parent.left
                                                    anchors.right: providerPlan.visible ? providerPlan.left : parent.right
                                                    anchors.rightMargin: providerPlan.visible ? Theme.spacingXS : 0
                                                    text: root.sourceName(providerCardDelegate.modelData)
                                                    font.pixelSize: Theme.fontSizeLarge
                                                    font.weight: Font.Bold
                                                    color: Theme.surfaceText
                                                    elide: Text.ElideRight
                                                    anchors.verticalCenter: parent.verticalCenter
                                                }

                                                StyledText {
                                                    id: providerPlan
                                                    visible: !providerCardDelegate.collapsed && !!providerCardDelegate.modelData.usage && !!providerCardDelegate.modelData.usage.plan
                                                    width: visible ? Math.min(implicitWidth, parent.width * 0.38) : 0
                                                    anchors.right: parent.right
                                                    anchors.verticalCenter: parent.verticalCenter
                                                    text: providerCardDelegate.modelData.usage && providerCardDelegate.modelData.usage.plan ? providerCardDelegate.modelData.usage.plan : ""
                                                    font.pixelSize: Theme.fontSizeSmall
                                                    color: Theme.surfaceVariantText
                                                    elide: Text.ElideRight
                                                }
                                            }

                                            DankActionButton {
                                                id: pinButton
                                                iconName: "push_pin"
                                                iconSize: Theme.iconSizeSmall
                                                buttonSize: Theme.buttonHeightXS
                                                checkable: true
                                                checked: root.isBarSourceSelected(root.sourceIdOf(providerCardDelegate.modelData))
                                                iconColor: checked ? Theme.primary : Theme.surfaceText
                                                backgroundColor: checked ? Theme.surfaceContainerHighest : "transparent"
                                                tooltipText: checked ? "Hide " + root.sourceName(providerCardDelegate.modelData) + " from bar" : "Show " + root.sourceName(providerCardDelegate.modelData) + " in bar"
                                                Accessible.name: tooltipText
                                                Accessible.checkable: true
                                                Accessible.checked: checked
                                                onClicked: root.toggleBarSource(root.sourceIdOf(providerCardDelegate.modelData))
                                            }

                                            DankActionButton {
                                                id: providerRefreshButton
                                                iconName: root.sourceFetching(root.sourceIdOf(providerCardDelegate.modelData)) ? "progress_activity" : "refresh"
                                                iconSize: Theme.iconSizeSmall
                                                buttonSize: Theme.buttonHeightXS
                                                iconColor: Theme.surfaceText
                                                backgroundColor: "transparent"
                                                tooltipText: root.sourceFetching(root.sourceIdOf(providerCardDelegate.modelData)) ? "Refreshing " + (providerCardDelegate.modelData.provider === "codex" ? "Codex accounts" : "Claude accounts") : (providerCardDelegate.modelData.origin === "cliproxyapi" ? "Refresh " + (providerCardDelegate.modelData.provider === "codex" ? "Codex accounts" : "Claude accounts") : "Refresh " + root.sourceName(providerCardDelegate.modelData))
                                                enabled: !root.sourceFetching(root.sourceIdOf(providerCardDelegate.modelData))
                                                RotationAnimation on rotation {
                                                    from: 0
                                                    to: 360
                                                    duration: 900
                                                    loops: Animation.Infinite
                                                    running: root.sourceFetching(root.sourceIdOf(providerCardDelegate.modelData))
                                                    onRunningChanged: if (!running)
                                                        providerRefreshButton.rotation = 0
                                                }
                                                onClicked: root.refreshProvider(providerCardDelegate.modelData.provider, true)
                                            }
                                        }

                                        Row {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            visible: !providerCardDelegate.collapsed && root.isBarSourceSelected(root.sourceIdOf(providerCardDelegate.modelData)) && providerCardDelegate.modelData.provider !== "opencode-zen" && contentWrapper.windowOptions(providerCardDelegate.modelData.provider, providerCardDelegate.modelData.usage).length >= 2
                                            StyledText {
                                                id: inBarLabel
                                                text: "In bar"
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                                anchors.verticalCenter: parent.verticalCenter
                                            }

                                            DCommonWidgets.DFilterChips {
                                                id: barWindowChips
                                                property var options: root.availableSourceWindows(providerCardDelegate.modelData)
                                                width: parent.width - inBarLabel.implicitWidth - parent.spacing
                                                model: options.map(function (option) {
                                                    return option.label;
                                                })
                                                currentIndex: {
                                                    var key = root.selectedSourceWindowKey(providerCardDelegate.modelData);
                                                    var index = options.findIndex(function (option) {
                                                        return option.key === key;
                                                    });
                                                    return index >= 0 ? index : 0;
                                                }
                                                showCheck: false
                                                showCounts: false
                                                chipHeight: Theme.buttonHeightXS
                                                chipPadding: Theme.spacingS
                                                onSelectionChanged: index => {
                                                    var options = root.availableSourceWindows(providerCardDelegate.modelData);
                                                    if (index >= 0 && index < options.length)
                                                        root.setSourceWindow(providerCardDelegate.modelData, options[index].key);
                                                }
                                            }
                                        }

                                        StyledText {
                                            readonly property real pace: root.accountPace(providerCardDelegate.modelData)
                                            visible: !providerCardDelegate.collapsed && isFinite(pace)
                                            text: "Usage pace " + pace.toFixed(1) + "× elapsed"
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: pace > 1 ? Theme.warning : Theme.surfaceVariantText
                                        }

                                        Item {
                                            width: parent.width
                                            height: Math.max(Theme.buttonHeightXS, updatedLabel.implicitHeight)
                                            visible: !providerCardDelegate.collapsed && (root.sourceUpdatedLabel(root.sourceIdOf(providerCardDelegate.modelData)) !== "" || root.sourceIsStale(root.sourceIdOf(providerCardDelegate.modelData)) || root.aliasEligible(providerCardDelegate.modelData) || root.validSourceId(root.sourceIdOf(providerCardDelegate.modelData)))

                                            StyledText {
                                                id: updatedLabel
                                                anchors.left: parent.left
                                                anchors.verticalCenter: parent.verticalCenter
                                                text: root.sourceIsStale(root.sourceIdOf(providerCardDelegate.modelData)) ? "Stale · " + root.sourceUpdatedLabel(root.sourceIdOf(providerCardDelegate.modelData)) : "Updated " + root.sourceUpdatedLabel(root.sourceIdOf(providerCardDelegate.modelData))
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: root.sourceIsStale(root.sourceIdOf(providerCardDelegate.modelData)) ? Theme.warning : Theme.surfaceVariantText
                                            }

                                            Row {
                                                anchors.right: parent.right
                                                anchors.verticalCenter: parent.verticalCenter
                                                spacing: Theme.spacingXS
                                                visible: !providerCardDelegate.collapsed

                                                DankActionButton {
                                                    objectName: "codexAccountAliasEdit"
                                                    visible: root.aliasEligible(providerCardDelegate.modelData) && !providerCardDelegate.aliasEditing
                                                    iconName: root.accountAlias(providerCardDelegate.modelData.sourceId) === "" ? "person_add" : "edit"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceVariantText
                                                    backgroundColor: "transparent"
                                                    tooltipText: root.accountAlias(providerCardDelegate.modelData.sourceId) === "" ? "Add a local account name" : "Edit local account name"
                                                    Accessible.name: tooltipText
                                                    onClicked: {
                                                        providerCardDelegate.aliasStatus = "";
                                                        providerCardDelegate.aliasEditing = true;
                                                    }
                                                }

                                                DankActionButton {
                                                    objectName: "accountGroupEdit"
                                                    visible: !providerCardDelegate.groupEditing
                                                    iconName: "folder_open"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceVariantText
                                                    backgroundColor: "transparent"
                                                    tooltipText: root.accountGroup(providerCardDelegate.modelData) ? "Edit account group" : "Add account to a group"
                                                    Accessible.name: tooltipText
                                                    onClicked: providerCardDelegate.groupEditing = true
                                                }

                                                DankActionButton {
                                                    objectName: "accountAlertMute"
                                                    visible: root.validSourceId(root.sourceIdOf(providerCardDelegate.modelData))
                                                    iconName: root.sourceAlertsMuted(root.sourceIdOf(providerCardDelegate.modelData)) ? "notifications_active" : "notifications_off"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceVariantText
                                                    backgroundColor: "transparent"
                                                    tooltipText: root.sourceAlertsMuted(root.sourceIdOf(providerCardDelegate.modelData)) ? "Unmute quota alerts" : "Mute quota alerts"
                                                    Accessible.name: tooltipText + " for " + root.sourceName(providerCardDelegate.modelData)
                                                    Accessible.checked: root.sourceAlertsMuted(root.sourceIdOf(providerCardDelegate.modelData))
                                                    onClicked: root.setSourceAlertsMuted(root.sourceIdOf(providerCardDelegate.modelData), !root.sourceAlertsMuted(root.sourceIdOf(providerCardDelegate.modelData)))
                                                }
                                            }

                                            Row {
                                                width: parent.width
                                                spacing: Theme.spacingXS
                                                visible: !providerCardDelegate.collapsed && providerCardDelegate.groupEditing
                                                DCommonWidgets.DTextField {
                                                    id: accountGroupField
                                                    objectName: "accountGroupName"
                                                    width: parent.width - groupSaveButton.width - parent.spacing
                                                    controlHeight: Theme.buttonHeightXS
                                                    text: root.accountGroup(providerCardDelegate.modelData)
                                                    placeholderText: "Group name"
                                                    Accessible.name: "Group for this account"
                                                    onAccepted: providerCardDelegate.saveGroup()
                                                }
                                                DankActionButton {
                                                    id: groupSaveButton
                                                    objectName: "accountGroupSave"
                                                    iconName: "check"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceText
                                                    backgroundColor: "transparent"
                                                    tooltipText: "Save account group"
                                                    Accessible.name: tooltipText
                                                    onClicked: providerCardDelegate.saveGroup()
                                                }
                                                DankActionButton {
                                                    iconName: "close"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceVariantText
                                                    backgroundColor: "transparent"
                                                    tooltipText: "Cancel account group"
                                                    Accessible.name: tooltipText
                                                    onClicked: providerCardDelegate.cancelGroup()
                                                }
                                            }
                                            StyledText {
                                                width: parent.width
                                                visible: providerCardDelegate.groupEditing && providerCardDelegate.groupStatus !== ""
                                                text: providerCardDelegate.groupStatus
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.warning
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        StyledText {
                                            visible: !providerCardDelegate.collapsed && !!providerCardDelegate.modelData.usage && providerCardDelegate.modelData.usage.creditsRemaining !== undefined
                                            text: "Credits remaining: " + (providerCardDelegate.modelData.usage ? providerCardDelegate.modelData.usage.creditsRemaining : "")
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                        }

                                        Column {
                                            id: bankedResetsSection
                                            width: parent.width
                                            spacing: Theme.spacingS

                                            Row {
                                                width: parent.width
                                                spacing: Theme.spacingXS
                                                visible: root.aliasEligible(providerCardDelegate.modelData) && !providerCardDelegate.collapsed && providerCardDelegate.aliasEditing
                                                DCommonWidgets.DTextField {
                                                    id: accountAliasField
                                                    objectName: "codexAccountAliasField"
                                                    width: Math.min(150, parent.width - aliasSaveButton.width - aliasCancelButton.width - parent.spacing * 2)
                                                    controlHeight: Theme.buttonHeightXS
                                                    text: root.accountAlias(providerCardDelegate.modelData.sourceId)
                                                    placeholderText: "Account name"
                                                    Accessible.name: "Local name for this Codex account"
                                                    onAccepted: providerCardDelegate.saveAlias()
                                                }
                                                DankActionButton {
                                                    id: aliasSaveButton
                                                    objectName: "codexAccountAliasSave"
                                                    iconName: "check"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceText
                                                    backgroundColor: "transparent"
                                                    tooltipText: "Save account name"
                                                    Accessible.name: tooltipText
                                                    onClicked: providerCardDelegate.saveAlias()
                                                }
                                                DankActionButton {
                                                    id: aliasCancelButton
                                                    objectName: "codexAccountAliasCancel"
                                                    iconName: "close"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceVariantText
                                                    backgroundColor: "transparent"
                                                    tooltipText: "Cancel account name"
                                                    Accessible.name: tooltipText
                                                    onClicked: {
                                                        providerCardDelegate.aliasStatus = "";
                                                        providerCardDelegate.aliasEditing = false;
                                                    }
                                                }
                                            }
                                            StyledText {
                                                objectName: "codexAccountAliasStatus"
                                                width: parent.width
                                                visible: providerCardDelegate.aliasEditing && providerCardDelegate.aliasStatus !== ""
                                                text: providerCardDelegate.aliasStatus
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.warning
                                                wrapMode: Text.WordWrap
                                            }
                                            visible: !providerCardDelegate.collapsed && providerCardDelegate.modelData.provider === "codex"

                                            Column {
                                                width: parent.width
                                                spacing: Theme.spacingXXS
                                                Row {
                                                    width: parent.width
                                                    spacing: Theme.spacingS
                                                    StyledText {
                                                        text: "Banked resets"
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        font.weight: Font.Medium
                                                        color: Theme.surfaceText
                                                    }
                                                    StyledText {
                                                        readonly property var summary: root.resetCreditsOf(providerCardDelegate.modelData.usage)
                                                        text: summary && summary.available !== null && summary.available !== undefined ? String(summary.available) + " available" : "Availability unknown"
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        font.weight: Font.Medium
                                                        color: Theme.surfaceVariantText
                                                        wrapMode: Text.WordWrap
                                                    }
                                                }
                                            }

                                            StyledText {
                                                width: parent.width
                                                readonly property var summary: root.resetCreditsOf(providerCardDelegate.modelData.usage)
                                                visible: !summary || summary.credits === undefined
                                                text: "Expiry details unavailable"
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                                wrapMode: Text.WordWrap
                                            }

                                            StyledText {
                                                width: parent.width
                                                readonly property var summary: root.resetCreditsOf(providerCardDelegate.modelData.usage)
                                                visible: !!summary && root.isResetArray(summary.credits) && summary.credits.length === 0
                                                text: "No reset dates were provided."
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                                wrapMode: Text.WordWrap
                                            }

                                            Column {
                                                id: resetExpiryFlickable
                                                readonly property var credits: {
                                                    var summary = root.resetCreditsOf(providerCardDelegate.modelData.usage);
                                                    return summary && root.isResetArray(summary.credits) ? summary.credits : [];
                                                }
                                                width: parent.width
                                                visible: credits.length > 0
                                                spacing: Theme.spacingXS

                                                Repeater {
                                                    model: resetExpiryFlickable.credits

                                                    Row {
                                                        id: expiryDelegate
                                                        required property var modelData
                                                        required property int index
                                                        width: resetExpiryFlickable.width
                                                        spacing: Theme.spacingS
                                                        readonly property var expiry: root.resetExpiryInfo(modelData)

                                                        StyledText {
                                                            id: resetIndexLabel
                                                            text: "Reset " + (expiryDelegate.index + 1)
                                                            font.pixelSize: Theme.fontSizeSmall
                                                            font.weight: Font.Medium
                                                            color: Theme.surfaceVariantText
                                                        }
                                                        StyledText {
                                                            width: Math.max(0, expiryDelegate.width - resetIndexLabel.implicitWidth - expiryDelegate.spacing)
                                                            text: expiryDelegate.expiry && expiryDelegate.expiry.kind === "never" ? "No expiry" : expiryDelegate.expiry && expiryDelegate.expiry.label ? expiryDelegate.expiry.label + (expiryDelegate.expiry.kind === "dated" && Number.isFinite(expiryDelegate.expiry.epoch) ? " · " + Qt.formatDateTime(new Date(expiryDelegate.expiry.epoch), "yyyy-MM-dd hh:mm") : "") : "Expiry unknown"
                                                            font.pixelSize: Theme.fontSizeSmall
                                                            color: expiryDelegate.expiry && expiryDelegate.expiry.urgent ? Theme.error : Theme.surfaceVariantText
                                                            wrapMode: Text.WordWrap
                                                        }
                                                    }
                                                }
                                            }

                                            StyledText {
                                                readonly property var summary: root.resetCreditsOf(providerCardDelegate.modelData.usage)
                                                visible: !!summary && summary.available !== null && summary.available !== undefined && root.isResetArray(summary.credits) && summary.available > summary.credits.length
                                                text: "Some reset dates were not provided."
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        // Error state for this provider
                                        Row {
                                            width: parent.width
                                            visible: !providerCardDelegate.collapsed && providerCardDelegate.modelData.origin !== "cliproxyapi" && (root.sourceError(root.sourceIdOf(providerCardDelegate.modelData)) !== "" || !!providerCardDelegate.modelData.error)
                                            spacing: Theme.spacingXS

                                            DankIcon {
                                                name: "warning"
                                                size: Theme.iconSizeSmall
                                                color: Theme.error
                                                anchors.verticalCenter: parent.verticalCenter
                                            }

                                            StyledText {
                                                width: Math.max(0, parent.width - Theme.iconSizeSmall - Theme.spacingXS)
                                                text: root.sourceError(root.sourceIdOf(providerCardDelegate.modelData)) || (providerCardDelegate.modelData.error ? "Account data is unavailable" : "")
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.error
                                                anchors.verticalCenter: parent.verticalCenter
                                                wrapMode: Text.WordWrap
                                            }
                                        }

                                        Row {
                                            width: parent.width
                                            spacing: Theme.spacingXS
                                            visible: !providerCardDelegate.collapsed && providerCardDelegate.modelData.origin !== "cliproxyapi" && root.sourceError(root.sourceIdOf(providerCardDelegate.modelData)) !== "" && (root.sourceHint(root.sourceIdOf(providerCardDelegate.modelData)) !== "" || root.sourceRecoveryCommand(root.sourceIdOf(providerCardDelegate.modelData)) !== "")
                                            StyledText {
                                                width: Math.max(0, parent.width - recoveryActions.width - Theme.spacingXS)
                                                visible: root.sourceHint(root.sourceIdOf(providerCardDelegate.modelData)) !== ""
                                                text: root.sourceHint(root.sourceIdOf(providerCardDelegate.modelData))
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                                wrapMode: Text.WordWrap
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            Row {
                                                id: recoveryActions
                                                spacing: Theme.spacingXXS
                                                DankActionButton {
                                                    iconName: root.sourceFetching(root.sourceIdOf(providerCardDelegate.modelData)) ? "progress_activity" : "refresh"
                                                    iconSize: Theme.iconSizeSmall
                                                    buttonSize: Theme.buttonHeightXS
                                                    iconColor: Theme.surfaceText
                                                    backgroundColor: "transparent"
                                                    tooltipText: "Retry " + (providerCardDelegate.modelData.provider === "codex" ? "Codex accounts" : "Claude accounts")
                                                    enabled: !root.sourceFetching(root.sourceIdOf(providerCardDelegate.modelData))
                                                    onClicked: root.refreshProvider(providerCardDelegate.modelData.provider, true)
                                                }
                                                DCommonWidgets.DButton {
                                                    text: contentWrapper.copiedProvider === providerCardDelegate.modelData.provider ? "Copied" : "Copy command"
                                                    iconName: contentWrapper.copiedProvider === providerCardDelegate.modelData.provider ? "check" : "content_copy"
                                                    visible: root.sourceRecoveryCommand(root.sourceIdOf(providerCardDelegate.modelData)) !== ""
                                                    onClicked: contentWrapper.copyRecovery(providerCardDelegate.modelData.provider)
                                                }
                                            }
                                        }

                                        Row {
                                            visible: !providerCardDelegate.collapsed && providerCardDelegate.modelData.provider === "opencode-zen" && root.providerBalanceText(providerCardDelegate.modelData.usage) !== ""
                                            spacing: Theme.spacingS

                                            StyledText {
                                                text: "Balance"
                                                font.pixelSize: Theme.fontSizeSmall
                                                color: Theme.surfaceVariantText
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                            StyledText {
                                                text: root.providerBalanceText(providerCardDelegate.modelData.usage)
                                                font.pixelSize: Theme.fontSizeSmall
                                                font.weight: Font.Medium
                                                color: Theme.surfaceText
                                                anchors.verticalCenter: parent.verticalCenter
                                            }
                                        }

                                        StyledText {
                                            visible: !providerCardDelegate.collapsed && providerCardDelegate.modelData.provider === "opencode-zen" && providerCardDelegate.modelData.usage && root.validNumber(providerCardDelegate.modelData.usage.availableDollars) !== null && ((root.validNumber(providerCardDelegate.modelData.usage.balanceDollars) !== null && Math.abs(Number(providerCardDelegate.modelData.usage.availableDollars) - Number(providerCardDelegate.modelData.usage.balanceDollars)) >= 0.01) || (root.validNumber(providerCardDelegate.modelData.usage.balanceMicroCents) !== null && Math.abs(Number(providerCardDelegate.modelData.usage.availableDollars) - Number(providerCardDelegate.modelData.usage.balanceMicroCents) / 100000000) >= 0.01))
                                            text: "Available: $" + Number(providerCardDelegate.modelData.usage.availableDollars).toFixed(2)
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                        }

                                        StyledText {
                                            visible: !providerCardDelegate.collapsed && providerCardDelegate.modelData.provider === "opencode-zen" && providerCardDelegate.modelData.usage && !!(providerCardDelegate.modelData.usage.billingMode || providerCardDelegate.modelData.usage.mode)
                                            text: {
                                                var mode = String(providerCardDelegate.modelData.usage.billingMode || providerCardDelegate.modelData.usage.mode).toLowerCase();
                                                if (mode === "prepaid")
                                                    return "Prepaid";
                                                if (mode === "payg" || mode === "pay-as-you-go" || mode === "pay_as_you_go")
                                                    return "Pay as you go";
                                                return providerCardDelegate.modelData.usage.billingMode || providerCardDelegate.modelData.usage.mode;
                                            }
                                            font.pixelSize: Theme.fontSizeSmall
                                            color: Theme.surfaceVariantText
                                        }

                                        Repeater {
                                            model: providerCardDelegate.collapsed || providerCardDelegate.modelData.provider === "opencode-zen" ? [] : root.providerUsageWindows(providerCardDelegate.modelData.provider, providerCardDelegate.modelData.usage)
                                            Column {
                                                id: quotaWindowDelegate
                                                required property var modelData
                                                width: providerCol.width
                                                spacing: Theme.spacingXXS
                                                visible: !!quotaWindowDelegate.modelData.window

                                                Item {
                                                    width: parent.width
                                                    height: Math.max(windowLabel.implicitHeight, windowValue.implicitHeight)
                                                    StyledText {
                                                        id: windowLabel
                                                        anchors.left: parent.left
                                                        text: quotaWindowDelegate.modelData.label + " · " + (root.usageDisplayMode === "remaining" ? "Remaining" : "Used")
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        color: Theme.surfaceVariantText
                                                    }
                                                    StyledText {
                                                        id: windowValue
                                                        anchors.right: parent.right
                                                        text: {
                                                            var usage = quotaWindowDelegate.modelData.window;
                                                            var pct = Math.round(root.displayPercent(usage));
                                                            var reset = root.formatTimeUntil(usage.resetsAt);
                                                            return pct + "%" + (reset ? " · " + reset : "");
                                                        }
                                                        font.pixelSize: Theme.fontSizeSmall
                                                        color: root.getUsageColor(quotaWindowDelegate.modelData.window.usedPercent)
                                                    }
                                                }
                                                Rectangle {
                                                    width: parent.width
                                                    height: Theme.spacingS
                                                    radius: Theme.cornerRadiusFull
                                                    color: Theme.surfaceContainerHighest
                                                    Rectangle {
                                                        width: Math.max(0, Math.min(1, root.displayPercent(quotaWindowDelegate.modelData.window) / 100)) * parent.width
                                                        height: parent.height
                                                        radius: parent.radius
                                                        color: root.getUsageColor(quotaWindowDelegate.modelData.window.usedPercent)
                                                        Behavior on width {
                                                            NumberAnimation {
                                                                duration: 300
                                                                easing.type: Easing.OutCubic
                                                            }
                                                        }
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                        }
                    }

                    // No providers
                    StyledText {
                        visible: !contentWrapper.preferencesExpanded && !root.standaloneViewActive && root.currentProviders().length === 0 && root.currentError() === "" && !root.isLoading
                        text: root.activeTab === "openai" ? "No Codex usage found. Run 'opentracker fetch codex' to configure." : root.activeTab === "claude" ? "No Claude usage found. Run 'opentracker fetch claude' to configure." : "No Opencode providers found. Run 'opentracker login opencode-go' to configure."
                        font.pixelSize: Theme.fontSizeMedium
                        color: Theme.surfaceVariantText
                        width: parent.width
                        wrapMode: Text.WordWrap
                        horizontalAlignment: Text.AlignHCenter
                    }
                }
            }
        }
    }
}
