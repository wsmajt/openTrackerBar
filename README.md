# OpenTrackerBar

<img src="Screenshot.png" width="529" height="824" alt="OpenTrackerBar on DMS Shell with usage indicators in the bar and an open Codex panel showing session and weekly limits" />


[DankMaterialShell](https://github.com/DankMaterialShell/DankMaterialShell) plugin that tracks Opencode Go usage limits, Opencode Zen balance, and OpenAI Codex and Claude usage limits, plus OpenRouter key spending and an experimental z.ai Global usage panel, via the [opentracker](https://github.com/wsmajt/opentracker) CLI.

## Requirements

- OpenTracker CLI `1.6.0` or newer: [source](https://github.com/wsmajt/opentracker) or [AUR](https://aur.archlinux.org/packages/opentracker-cli). Check the installed version with `opentracker version`.
- The Antigravity tab in the upcoming OpenTrackerBar `1.6.1` release requires OpenTracker CLI `1.6.1` and a signed-in `agy` `1.5.22` or newer.

## Install

```bash
dms plugins install openTrackerBar
```

Then add the widget to a DankBar in DMS settings.

Alternatively, find OpenTrackerBar by searching in DMS Settings → Plugins, or browse the [Dank plugins directory](https://duxlabs.dev/plugins).

## Setup

```bash
opentracker login opencode
# Sign in at the page that opens; OpenTracker imports the session cookies
# automatically and stores them in the system keyring. If the account has
# more than one workspace, choose one from the list during login.

opentracker fetch opencode-go
# Go usage limits for the selected workspace

opentracker fetch opencode-zen
# Zen balance; uses the same OpenCode login

opentracker fetch codex
# Shows OpenAI/Codex primary and secondary usage windows

opentracker fetch claude
# Requires an opentracker build with Claude support and configured Claude access
```

## Usage

Enable `OpenTrackerBar` in DankMaterialShell settings. Click the widget and scroll the provider row horizontally. Cursor sits alongside Kimi. The fixed **⋯** menu on the right opens **Subscriptions**, **History**, and **Reminders** in the same panel. Select any provider to return to its usage view. The OpenCode tab groups Go quota and the Zen pay-as-you-go balance.

- Zen shows a dollar balance, not a usage percentage. A zero balance is displayed as `$0.00`.
- Automatic refresh uses the configured interval; manual refresh adds `--force`.
- Each source has its own last-successful-update time. Failed refreshes preserve the last available data and show an error; data older than two refresh intervals is marked stale.
- Use the pin button on each provider card in the widget popout to show or hide Go, Zen, Codex, and Claude independently in the bar. Any combination is supported and saved immediately; no source is selected automatically. With all sources deselected, a small placeholder keeps the widget accessible so you can open it and pin a provider again. Adding Claude does not change existing pin selections.
- Older `barProvider` settings are used only until you make your first selection: `opencode` becomes Go + Zen, `openai` becomes Codex, and `auto`, `both`, or an unset value become all three sources.
- Hover over the bar for quota-window, reset, and balance details.
- Pinned Go, Codex, and Claude cards let you choose which available quota window appears in the bar. Claude supports five-hour, weekly, and optional Sonnet/Opus windows; only returned windows and plan information are shown. The cards and notifications still cover all available windows; Zen remains a dollar balance.
- Refresh a single source from its card without refetching the others. Error hints offer a fixed recovery command to copy; the widget never runs login or installation commands for you.
- Project links in settings open GitHub in your browser. Giving the project a star is an explicit action on GitHub, not an automatic action by the plugin.

Provider authentication and cookies are handled by opentracker, not by this plugin.

### CLIProxyAPI accounts

With a compatible `opentracker` build and CLIProxyAPI configured, the existing Codex and Claude tabs also show proxy accounts returned by `opentracker fetch codex` and `opentracker fetch claude`. Each account can be pinned and configured independently; existing pins do not change. Refreshing an account refreshes its entire provider family, as the CLI does not provide a per-account fetch.

The CLI combines a local Codex account with a matching proxy account only when the match is unambiguous; Codex credentials that share an account ID, such as seats in the same Team or Business workspace, each appear as their own card. If a fetch partially succeeds, successful accounts are updated and the widget warns that some accounts could not be refreshed. Previous data for missing accounts remains available until a complete successful refresh, with its original update time.

Account identifiers are retained in local DMS plugin settings and alert state to keep pins and alert history associated with the correct account. Proxy accounts are identified by their CLIProxyAPI auth index, so seats that share an account ID keep separate pins and history. Pins saved by older widget versions that keyed Codex accounts by account ID no longer match; pin those accounts again if they disappear from the bar. When an email is available, the widget shows only a masked hint in account labels; it does not store the full email in settings or alert state. Proxy credentials and configuration remain managed by opentracker.

On an expanded Codex proxy card, select the small add/edit name action to open the alias editor. Save with the checkmark or Enter; cancel with the close button. The short label replaces the masked email in the bar and popout, stays in local DMS settings under the account’s auth index, and does not change opentracker credentials. Email addresses and token-like strings are rejected; saving a blank name clears it.

Each account card can be collapsed and expanded individually. Eligible proxy account cards retain their collapse state in local widget settings. The popout caps the account list at the height of the first three cards or the available screen space, whichever is smaller.

The icon next to **Codex** switches between cards and a compact account list. Its tooltip names the action. The list shows remaining percentages, known reset times and freshness. **Details** switches to the card view and scrolls to the selected account. Both compact mode and its sort order are saved locally. Use local groups and the attention filter to narrow the list without merging accounts or changing credentials. Individual proxy account quota alerts can be muted without changing their pins.

The order control cycles between the default CLI order, most session headroom and next reset. Unavailable or stale readings do not take priority over fresh readings. On supported usage windows, the pace hint compares observed usage with elapsed time; it does not forecast exhaustion.

Codex cards show available banked resets when opentracker reports them; an unknown count is not treated as zero. This information is read-only: the widget does not provide or execute a reset action.

Reported expiry dates are listed separately for each reset and highlighted red when five hours or less remain. A missing expiry is unknown; an explicit `null` means no expiry. Some providers may not return a complete list.

The Codex tab also has a **Subscriptions** disclosure you can open on demand. It runs `opentracker subscriptions codex` and lists the subscription entries the command reports, one per ChatGPT workspace. It requires an `opentracker` build supporting the command and a configured CLIProxyAPI management key. The data is requested when you open the disclosure, not during periodic quota refreshes. Workspaces without a confirmed subscription date are not listed. A failed, timed-out, or unreadable read, including one from an installed CLI too old to know the command, shows an error inside the disclosure only; quota data and refreshes are untouched.

Each entry shows a billing cadence such as monthly or annual when the service reports one. A live-confirmed renewal is shown as a planned renewal with its date; a live-confirmed non-renewal shows the access end date and states it does not auto-renew. With no renewal flag, only the period end date is confirmed, and renewal stays unconfirmed. The disclosure is read-only: it shows no exact next-payment dates and offers no renewal or payment actions.

In the popout preferences, choose whether email labels show a short prefix or the full domain, and select the masking character and its length. Domain mode reveals the email provider, but not the account's local part.

You can also hide all provider labels in the bar, leaving only icons and values. Cards and tooltips remain unchanged.

### Aggregate Codex bar item

In the popout preferences, **Aggregate Codex bar item** replaces your pinned Codex sources in the bar with one aggregate entry. It is off by default and does nothing unless at least one Codex source is pinned. The entry counts every Codex account in the current results, not only the pinned ones. It is display-only: it does not switch or rank accounts, and the Codex tab still shows each account individually.

Each account is counted once, as ready, exhausted, stale, or unknown. An account is ready when both its primary and weekly windows are under 100% used, exhausted when either window reports 100% or more, stale when its data is older than two refresh intervals, and unknown when no update time or a required window is missing. Stale or incomplete data never counts as ready or exhausted.

The bar entry shows `ready/total ready` and appends an unknown count when one is present. Hovering over it lists all four counts. Alerts, pins, and cards are unchanged.

### OpenRouter spending

Next to the Opencode, Codex, and Claude tabs, an **OpenRouter** tab button opens an on-demand spending panel. It stays highlighted while open, the other tabs deselect, and picking any of them closes the panel. Opening the panel starts a fetch when it has no data and no status message yet; a **Refresh OpenRouter usage** button in the panel re-runs the fetch whenever one is not already running and reads `Loading…` while it runs. OpenRouter data is never requested during periodic quota refreshes, and it is not part of bar pinning or notifications.

It requires an `opentracker` build supporting `opentracker fetch openrouter` and an OpenRouter API key configured through opentracker: save one with `opentracker login openrouter` or set `OPENTRACKER_OPENROUTER_API_KEY`. The key is handled by opentracker, not by this plugin.

The panel lists what OpenRouter reports for the current key, as dollar amounts: lifetime **Total usage**, **Daily**, **Weekly**, and **Monthly** spends, a **Limit** line and a separate amount **remaining**, each shown when reported, and **No spending cap** when the key is explicitly uncapped. A **Limit cadence** line appears when a reset cadence is reported, and a BYOK line states whether bring-your-own-key spending counts toward the limit. A reported zero is shown as `$0.00`; a missing line means OpenRouter did not report the value.

Failures show inside the panel only, leaving quota data and periodic refreshes untouched: an unconfigured key says to run `opentracker login openrouter`, and a missing CLI, a CLI too old to know the command, a timeout, or output this view cannot read each show their own message.

### Z.ai usage (experimental)

Next to the **OpenRouter** button in the tab row, a **Z.ai** button opens an experimental z.ai Global usage panel. Like the OpenRouter panel, it is requested on demand and never during periodic quota refreshes: opening the panel starts a fetch when it has no data and no status message yet, and a **Refresh** button re-runs the fetch whenever one is not already running. The panel is marked **Experimental**.

It requires an `opentracker` build supporting `opentracker fetch zai` and a z.ai Global API key configured through opentracker: save one with `opentracker login zai` or set `OPENTRACKER_ZAI_API_KEY`. The key is handled by opentracker, not by this plugin.

The panel lists the plan level when z.ai reports one, and one row per reported window, **5-hour** and **Weekly**, with the used percentage, the reset time when z.ai supplies one, and a progress bar colored by usage. A reported zero is shown as `0% used`; missing windows and reset times are not invented. Failures show inside the panel only: an unconfigured key says to run `opentracker login zai`, and a missing CLI, a CLI too old to know the command, a timeout, or output this view cannot read each show their own message. The z.ai provider is experimental in opentracker itself; see the opentracker README for its limits.

### DeepSeek balance

Next to the **Z.ai** button in the tab row, a **DeepSeek** button opens a DeepSeek balance panel. Like the OpenRouter and Z.ai panels, it is requested on demand and never during periodic quota refreshes, and it is not part of bar pinning or notifications: opening the panel starts a fetch when it has no data and no status message yet, and a **Refresh** button re-runs the fetch whenever one is not already running; after a failure the button reads **Retry**.

It requires an `opentracker` build supporting `opentracker fetch deepseek` and a DeepSeek API key configured through opentracker: save one with `opentracker login deepseek` or set `OPENTRACKER_DEEPSEEK_API_KEY`. The key is handled by opentracker, not by this plugin.

The panel lists one row per currency DeepSeek reports, **USD** or **CNY**: the total balance, with the granted and topped-up amounts when DeepSeek reports the split, exactly as returned. A zero total is highlighted in the error color. When DeepSeek reports the balance as insufficient for API calls, the reported balance rows are still shown alongside a distinct insufficient-balance warning; a no-balance-report notice appears only when DeepSeek returns no balances at all. Failures show inside the panel only: an unconfigured key says to run `opentracker login deepseek`, and a missing CLI, a CLI too old to know the command, a timeout, or output this view cannot read each show their own message. This is a prepaid balance, not usage quota windows; see the opentracker README for the provider's details.

### Provider icons

Each provider visible in the bar has its own SVG brand mark in the plugin's `icons` directory; no provider is rendered with a generic or missing icon. Codex and OpenCode Go ship separate light and dark variants; other providers use a single mark. OpenCode Go and Zen share the OpenCode mark because they are the same service and login, and a CLIProxyAPI account uses the mark of the Codex or Claude family it appears in.

Third-party marks are used only as local brand logos for their provider. Their source and license are recorded in `icons/ATTRIBUTION.txt`; when a new provider mark is added, add its entry there too.

### Display and notifications

Open the preferences section in the widget popout to choose **Used** or **Remaining**. The setting applies to quota percentages and progress bars, not to the Zen dollar balance. Warning colors always reflect usage: 5% remaining is still a high-usage warning.

Notifications are opt-in. Enable them in the same section for Go, Codex, and Claude quota alerts at 80% and 95% used and a Zen low-balance alert. The Zen threshold is editable and defaults to `$1.00`. Pinning controls bar visibility only; it does not enable or disable monitoring.

The first successful observation establishes a quiet baseline. Alerts report subsequent threshold crossings, not old readings at startup. Enabling notifications or changing the Zen threshold also establishes a new baseline. Quota alerts use each window independently; repeated readings do not repeat an alert. Zen alerts trigger at or below the configured balance, and a top-up above it allows a future alert.

Desktop notifications are sent through the host's `dms notify` command at normal urgency and respect the notification daemon's Do Not Disturb rules. Alert state is stored through DMS's plugin-state API to prevent duplicates after a restart.

### Optional local OpenCode statistics

Enable local statistics in the popout preferences for a small **today's tokens and sessions** summary in the Opencode tab. This is local activity, not a usage limit or Zen balance, and is not included in bar pinning or quota alerts.

This requires an opentracker build supporting `opentracker stats opencode` and an installed OpenCode CLI supporting `stats --json --standalone --days 0`. No cost estimates, project paths, messages, model lists, or historical charts are displayed. If the widget reports that the OpenCode CLI was not found, install it or make it visible outside terminals: opentracker checks `OPENCODE_BIN`, then `PATH`, then `~/.bun/bin`, `~/.local/bin`, and `/usr/local/bin`.

Statistics are requested only when the summary is enabled and the Opencode tab is open, with a five-minute cache and an explicit refresh action. They are not part of periodic quota refreshes. The CLI delegates aggregation to OpenCode rather than reading its database directly; OpenCode may create or migrate its own local storage when invoked.

## Development checks

```bash
node --test tests/provider-logic.mjs
node --test tests/zai.test.mjs
tests/reset-credits-qml.sh
```

These offline tests exercise the plugin's JavaScript helpers with synthetic fixtures. The QML test requires Qt 6's `qmltestrunner` and checks reset-credit sequences in a real Qt delegate. None of these tests runs opentracker or authenticates; they do not validate the rendered DMS interface.

## Credits
[zakstam](https://github.com/zakstam/dms-codexbar) - dms-codexbar
### Copilot and Kimi Code

**Copilot** shows the personal GitHub billing report for the current UTC month, without inferring an included allowance or percent remaining. Supply a classic GitHub PAT through `OPENTRACKER_COPILOT_TOKEN`. Organization-managed seats are not included.

**Kimi** shows experimental Kimi Code quota windows, not Moonshot billing. Configure `OPENTRACKER_KIMI_ACCESS_TOKEN` and, for an international account, set `OPENTRACKER_KIMI_REGION=global`. The CLI accepts `OPENTRACKER_KIMI_API_KEY` as an experimental fallback. Both views fetch on demand; neither has been validated against a live plan in this development environment.

### Cursor usage (experimental, Linux)

The **Cursor** tab reads personal plan usage through `opentracker fetch cursor` when opened. Run `cursor-agent login` before opening or refreshing the tab. OpenTracker uses that sign-in without importing browser cookies or changing the CLI's settings. The card shows the reported usage percentage and cycle date when available, or reported plan spend without a percentage. It is not part of periodic quota refreshes. The integration uses an undocumented endpoint and has been tested with fixtures, not a live account in this development environment.

### Antigravity usage (experimental)

Open **Antigravity** after installing and signing in to Google's `agy` CLI (`1.5.22` or newer). Select refresh to retrieve reported five-hour and weekly limits by model group. This starts the CLI's `usage` subcommand, which may initialize its configured plugins and MCP servers but does not start a conversation. The tab does not combine groups, guess missing readings or refresh automatically.

Run `agy usage --output-format json` to check the source report directly. OpenTracker excludes Antigravity from `fetch all`, skips the usage cache, and does not record its readings in local history. This integration is experimental and has been tested with fixtures, not a live account in this development environment.

### Subscriptions, history and reminders

**Subscriptions** lists the reported dates from `opentracker subscriptions all`, currently covering Codex through CLIProxyAPI and OpenCode Go. It lets you filter by provider and renewal status. It shows an access period or renewal status, not a confirmed card charge. Codex workspace subscription rows remain separate from per-seat limits.

**History** shows the latest local measurements alongside the previous saved reading for the same source. Select **Record now** to explicitly collect a sample. The history covers up to 14 days; proxy sources without verified identity are excluded. Balance changes are not spending totals.

**Reminders** are off by default. While the view is active, it checks Codex plan dates only if the endpoint provides both an exact time and independent account confirmation. Quota reset reminders also require opting in to history recording. Missing and unverified dates do not trigger alerts. Reset confirmation requires a newer observed window with lower usage across the reset boundary. Delivery is local and deduplicated for the current widget session.
