# Development notes

These notes document the architecture and the non-obvious QML behaviour behind
the HIVE Witness plugin. They are aimed at contributors; user-facing
documentation is in the top-level [`README.md`](../README.md).

## Project layout

```
Logic/
  HiveLogic.qml   all data, fetching and calculations
  HivePanel.qml   the single layout used by both surfaces
  HiveLogo.qml    the Hive mark, shared by the panel and both bar pills
  Sparkline.qml   7-day canvas
assets/
  hive.svg        the Hive logo
Daemon.qml        the single poller, alert owner and IPC surface
Widget.qml        bar pill + popout consumer
DesktopWidget.qml desktop card consumer
Settings.qml      plugin settings UI
tests/
  logic.test.js   offline tests for the pure helper functions
```

`Daemon.qml` instantiates `HiveLogic` with `poller: true` and publishes a
snapshot through a plugin global var. `Widget.qml` and `DesktopWidget.qml`
instantiate `poller: false` consumers and pass them to `HivePanel` as `logic`,
so neither surface fetches or re-implements a figure.

## Shared polling

DMS creates the daemon once per enabled plugin, independent of bars and desktop
placements. It owns the timers, `curl` processes, notifications and persisted
alert baselines. On every meaningful state change it debounces for 150 ms and
writes one snapshot with `PluginService.setGlobalVar(pluginId, "snapshot", ...)`.

Consumers read the same snapshot on completion and through
`PluginService.globalVarChanged`. Applying a snapshot triggers their property
change handlers, but `_queuePublish()` returns immediately when `poller` is
false, so there is no echo. A consumer refresh increments a `refreshTick` global
var; the daemon listens for it and calls `refreshAll()`.

Global vars are in-process only and cleared on a shell restart, so the daemon
republishes after every load. The daemon also exposes:

```sh
dms ipc call hiveWitness status
dms ipc call hiveWitness refresh
```

`status` returns rank, role, missed total, last block, value, fallback/busy/error
state and the last update. The consumer hosts use `hostService` / `hostPluginId`
rather than `pluginService` / `pluginId`; otherwise the desktop host's own
properties of those names would shadow the HiveLogic bindings.

## Panel sizing

`HivePanel` is an `Item` wrapping a `Column`. An `Item` defaults its height to
`implicitHeight`, and a bare `Item` leaves that at zero — it has no way to pick
up a child `Column`'s height the way `Column` does.

The desktop card hid this because it anchored `fill`, so the host supplied the
height. The bar popout supplies none, so the panel collapsed and the popout
showed only its own header. `HivePanel` therefore declares:

```qml
implicitHeight: col.implicitHeight + panel.padY * 2
```

Both hosts size the panel from content. The desktop card anchors left/right plus
`height: implicitHeight` rather than `fill`, which keeps the two surfaces on the
same sizing code.

`DesktopWidget.qml` carries `defaultHeight` 430 / `minHeight` 418 so the taller
powerdown state, the optional Savings row and the Last block row cannot clip.
The panel is top-anchored, so surplus space in the inactive state appears at the
bottom. Bump `popoutHeight` and `defaultHeight` together if rows are added. The
popout is 440 high in the data state and 230 in the no-account setup state
(measured from a rendered panel, not estimated).

## External links

The account handle and the footer link open the account page; the rank badge
opens the witness page. Both are built in `HiveLogic`:

```qml
readonly property string profileUrl: hd._profileUrl(hd.explorerBase, hd.accountName)
readonly property string witnessUrl: hd._witnessUrl(hd.explorerBase, hd.accountName)
```

`explorerBase` is a setting and is therefore untrusted. `_explorerBase()` only
accepts `http(s)`, rejects whitespace and quoting characters, and strips trailing
slashes; anything else falls back to `https://banksia.io`. The helpers repeat the
account-name regex and return `""` for an invalid name, so a missing or bad
setting can never produce a half-built URL or reach `Qt.openUrlExternally`.

The links are plain `MouseArea`s over the text/badge rather than `Text` anchors,
so the click target is the visible glyphs and the desktop card's background
refresh is not triggered. Opening a link never goes through `curl` or the plugin
process interface. The footer label is `_explorerName()`, the host of the
configured base, so a custom explorer is named correctly.

## RPC failover

`rpcUrl` and `rpcFallback` are untrusted settings. `_rpcUrl()` accepts only
`http(s)`, rejects whitespace and quoting, and strips trailing slashes; an
invalid primary falls back to `https://api.hive.blog` and an invalid fallback
disables itself. Both URLs reach `curl` as single argv elements.

A poll makes **one** retry, never a loop:

- `_rpcAttempt` is reset by `refresh()` and set to 1 by `_tryFallback()`.
- A curl failure, empty/bad JSON, an RPC error or a missing account all flow
  through the same `onExited` path and can trigger the fallback.
- `activeRpc` records the node that actually served the successful poll. The
  binary rank search uses `activeRpc` rather than the configured primary, so it
  never mixes data from two nodes.
- `usingFallback` compares `activeRpc` with `rpcPrimary`; the status line appends
  `fallback` while the fallback is the source. If both fail, the error is
  prefixed with `fallback:` so the failure is not mistaken for the primary's.
- The schedule call is enrichment only; an error on id 7 is skipped so a node
  that does not serve it cannot fail the whole poll.

## Notifications

`_prevMissed` and `_prevRank` start at `-1`, meaning no baseline. The first
successful poll records the current values without alerting; later polls compare
and then advance the baseline. `_trackMissed()` runs from `_parse` as soon as the
witness record is known, while `_trackRank()` runs from `_parse` when the rank is
inside the window and from `_compare()` when the binary search finds it.
`_resetTrackers()` runs on account change and for non-witness accounts.

Alert flags are normalised by `_flag()` because a stored value can be a bool or a
string, and `"false"` is truthy in JavaScript. Baselines advance even when an
alert is disabled, so enabling it later cannot fire for a past change. Rank
alerts also honour `alertCooldown`; the last rank-notification time is in
memory, so a restart clears the cooldown. Missed-block alerts are immediate.
Alerts are evaluated on the chain refresh interval, so a shorter `refreshMinutes`
makes them timelier.

Baselines are persisted through `hostService.loadPluginState()` /
`savePluginState()` under `lastMissed:<account>` and `lastRank:<account>`. The
daemon is the only writer, so no second surface can race the same keys. A fresh
install has no state and records a baseline; a restart restores the previous
session's values and can report a change that happened while the shell was off.

Only the daemon sets `notificationsEnabled: true`; every consumer leaves it
false, which prevents duplicate events. Delivery is
`Quickshell.execDetached(["dms", "notify", ...])`; dms must be on `PATH` and the
plugin already declares the `process` permission.

## Icon dependency

The panel and logo use `DIcon` from `qs.DCommon.Widgets`. That component arrived
with DMS's breaking `Dank*` → `D*` rename in 2.0, so `plugin.json` requires
`>=2.0.0`; the old `DankIcon` shim would emit a deprecation warning on every
load.

## Bar pill width

Both pill texts have **no `width` binding**; only `elide` is set. Three
successive wrong versions all passed `qmllint` and looked reasonable:

1. `width: Math.min(implicitWidth, 72)` — a hard cap that overrides the width the
   bar hands the pill, so a long label overflows a narrow slot.
2. Capping off `pill.width` — this feeds back. `pill.width` defaults to
   `implicitWidth`, which comes from the `Row`, which comes from this text. The
   pill collapses to the logo alone and the label is cropped.
3. Capping off `parent.width` — the inner `Row`/`Column` is `anchors.centerIn`,
   so `parent.width` is 0 and the label elides away entirely.

The bar owns the slot; the pill sizes to its content and reports the width it
needs via `implicitWidth`. `elide` is a last resort if the bar clips anyway.

The selected figures come from `HiveLogic.barParts(mode)` rather than a binding
in `Widget.qml`, so the horizontal and vertical pills cannot disagree and the
rule is covered by the Node tests. A non-witness has no rank or votes, but still
has a portfolio: the value modes show `valueCompact`, while the rank modes fall
back to the account name.

Do not try to verify this with a headless probe alone. `quickshell -p` cannot
answer questions about a positioner whose input changes at runtime: without a
window there is no polish pass, so a `Row` can keep whatever it measured at
construction and report a stale `implicitWidth`. Set the text **before**
construction when probing, then check the live bar for the runtime-change path.

## The logo

`assets/hive.svg` is the Hive mark, vendored so the plugin does not hotlink it.
`Logic/HiveLogo.qml` wraps it so the panel and both bar pills cannot disagree on
sizing or on how the error state reads.

- **Sized by height.** The artwork is 220x190, not square, so fixing both width
  and height would squash the chevrons. `implicitWidth` is derived from
  `aspect` (220/190). At `size: 26` the logo is 30x26; at the pill's 16 it is
  19x16.
- **`sourceSize` tracks the display size and `devicePixelRatio`**, so it
  rasterises at the size actually drawn rather than being scaled down from
  220x190.
- **Not tinted.** The brand red is in the file's own fill. Recolouring a logo
  makes it a different logo.
- **Error dims rather than swaps.** A failed node call drops the mark to 40%
  opacity; the footer carries the specifics. A missing chain connection is a fact
  about the data, not about which chain it is.
- **Falls back to `hexagon` on `Image.Error` only**, not on "not ready yet" —
  testing for not-ready flashes the glyph for a frame on every start.

Relative URLs (`Qt.resolvedUrl("../assets/...")`) resolve correctly under DMS.
Under standalone `quickshell -p` they may resolve to a `qrc:` black hole, so a
headless probe should use an absolute path. That is a probe artefact, not a
plugin problem.

## Powerdown

Shown as two lines because it is the one figure that needs both halves at once:

```
3,016 HIVE ($164.13)
powerdown in 18hrs 42mins · 7/13 left · ends 3 Feb 27
```

- **Amount is one cycle, not the whole schedule.** Hive withdraws once a week at
  exactly `vesting_withdraw_rate`, so that rate is what lands next — not
  `to_withdraw − withdrawn`, which is the same drip repeated over every cycle
  still to run and reads as a wildly inflated number next to a countdown.
- **Countdown** is time to `next_vesting_withdrawal` — the next drip, not the
  end of the powerdown. A 30-second timer in `HiveLogic` keeps it live between
  polls.
- **Cycles** are `to_withdraw / rate` total and the remainder left.
- **End date** is `(cyclesLeft − 1) × 7 days` after the next withdrawal, formatted
  in UTC by `_shortDate()`. It is the last scheduled drip, not a chain field, so
  it is shown as a date estimate.

### Timezone

Hive returns timestamps with **no zone suffix** (`2026-10-13T06:33:12`) that are
in fact UTC. `new Date(iso)` reads those as *local* time, which is wrong by the
host's UTC offset. Every parse goes through `_utcMs()`, which appends `Z` when no
offset is present.

## Currency and FX

Settings → *Display currency*: USD, AUD, NZD, CAD, GBP or EUR. Default USD.

Every money figure — total value, HIVE price, the powerdown drip — renders in the
selected currency. HBD is converted with it.

Both price sources quote in USD and the display currency is applied once, on the
way out (`price = priceUsd × fxRate`). That is deliberate:

- The node's `get_ticker` returns HIVE in **HBD**, a dollar. Treating it as
  already-displayed would be right only in USD.
- HBD is dollar-pegged, so `hbdSide` is converted by the same rate. Adding it at
  1:1 would read wrong by the entire exchange rate.
- The sparkline is a USD series, but it normalises to its own min/max, so its
  shape is unchanged by any constant factor. **Percentages need no conversion at
  all**, being ratios of one series.

In a non-dollar display the card prints the rate it used (`1 USD = 1.4371 AUD`)
under the price, so the HBD conversion is visible rather than implied.

### Where the rate comes from

A dedicated FX provider, not a cross rate through HIVE. Hive is not quoted in
most of these currencies, so deriving AUD by dividing HIVE/AUD by HIVE/USD leans
on CoinGecko quoting a pair that need not exist.

| | source | gives |
|---|---|---|
| primary | `api.frankfurter.dev/v1/latest?base=USD&symbols=AUD` | ECB reference rates, no key |
| fallback | `open.er-api.com/v6/latest/USD` | same shape, used only if the primary fails |

Both answer with a top-level `rates` object quoted **per 1 USD**, so one parser
(`_fxRate`) reads either and the fallback is genuinely interchangeable.

`curCode` is validated against a fixed `currencies` table before it reaches a
URL, so a hand-edited or stale setting falls back to USD rather than being
interpolated into the query string.

The rate rides the **same clock as the price**, since it is applied to it.

### Degradation

USD needs no rate and never blanks. For other currencies, a failed or in-flight
FX poll:

- keeps the **last good rate** — a dropped poll does not re-price a working card;
- **clears** the rate when the currency itself changes, since a rate for AUD is
  worse than no rate at all when NZD is selected;
- hands over to the fallback before reporting anything, so one provider having a
  bad day does not blank the card. Each poll gets **one** fallback attempt
  (`fxAltTried`), so the two cannot ping-pong against each other;
- makes money rows read `—` rather than a fake `0`, and reports `no AUD rate` in
  the footer. The powerdown line drops its cash half and keeps the HIVE figure,
  which is chain truth;
- discards an answer that arrives after the currency moved, and asks again.

### Two bugs worth not reintroducing

**A `Process.command` binding is evaluated a turn after the value it reads
changes.** `fxProc` originally built its URL from `curCode` inside the binding.
By the time it was evaluated, `curCode` had already moved on, so the launch
carried `base=USD&symbols=USD` — which the provider rejects as a bad currency
pair. It looks like a provider problem and is not one. The fix is to **pin the
value to a plain property immediately before `running = true`**. `cgProc`'s API
key uses the same pattern.

**A derived binding can read stale inside its own change handler.**
`onCurCodeChanged` originally tested `hd.needsRate`, which is derived from
`curCode`; it still held the *previous* currency's answer, so the handler took
the USD branch and never started the fetch. Read `curCode` directly there.

## Price and the sparkline

`GET api.coingecko.com/api/v3/coins/hive/market_chart?vs_currency=usd&days=7` —
no key required. An optional demo key goes out as the `x-cg-demo-api-key` header
and lifts the rate limit.

- **Price** is CoinGecko's, falling back to the node's `get_ticker` `latest` if
  CoinGecko is down. The HIVE price row names which one is live.
- **24h** is computed from the same series (nearest point to 24h ago), so price
  and change never come from two different providers. It is then applied to the
  balances weighted by exposure. The pill shows both the absolute change in the
  display currency and the percentage; both come from the same before/after
  value.
- **7d** is the plain change across the window, shown as the pill beside the
  `PRICE · 7 DAYS` heading. The line is tinted by its direction.
- **Sparkline** is 34px, normalises to its own min/max, draws three faint
  horizontal guides, and uses a 2px horizontal plot pad so the first/last point
  markers are not clipped. Hover snaps to the nearest recorded sample and shows
  the value in the display currency; the tooltip is withheld when a non-dollar
  rate is missing rather than mislabelling USD figures.
- The chart is indented to `rankIndent`, so its left edge lines up with the rank
  badge. `Canvas.Immediate` keeps the crosshair responsive; the hover `MouseArea`
  uses `acceptedButtons: Qt.NoButton` so clicks still reach the host's refresh
  surface.

The node and CoinGecko are polled on separate clocks. CoinGecko is rate limited
keyless, so its floor is 10 minutes regardless of the node's refresh interval. A
CoinGecko failure never blanks the witness data — it falls back and shows
`market: <reason>` in the footer.

## Freshness and staleness

The footer shows relative ages (`updated 2m ago · market 4m ago`) rather than
clock times. `nodeUpdated` and `cgUpdated` are epoch timestamps set on success,
and the 30-second `_now` tick recomputes both.

`_stale(age, minutes, floor)` flags data older than two refresh intervals, with a
15-minute floor for the chain and a 30-minute floor for the market. The footer
turns warning-coloured when either source is stale; `nodeStale` also drops the
`live` prefix and appends `stale` to the status line. The daemon publishes
`nodeUpdated` in the shared snapshot so consumers compute the same ages.

## On-chain source

`https://api.hive.blog` — one **batched** request per refresh:

| id | method | gives |
|---|---|---|
| 1 | `get_witness_by_account` | votes, `total_missed`, or `null` if not a witness |
| 2 | `get_accounts` | balances, vesting shares, powerdown fields |
| 3 | `get_dynamic_global_properties` | HP-per-VEST rate, chain time |
| 4 | `get_witness_count` | denominator for the rank |
| 5 | `get_witnesses_by_vote` (window) | rank, usually in this one response |
| 6 | `get_ticker` | HIVE price in HBD, and its 24h move (fallback) |
| 7 | `get_witness_schedule` | `max_voted_witnesses`, round schedule |

### Witness health

- **Role** is derived from `max_voted_witnesses` in call 7, not a hard-coded 20:
  the top slice is elected and everything below is a backup. The 21st slot is a
  standby chosen per round, so it is deliberately not inferred from rank — the
  plugin polls far slower than a round and would show stale information.
- **Last block** is `head_block_number − last_confirmed_block_num` from the same
  poll. Hive blocks are three seconds, so the gap is converted with `ago()`
  rather than the local clock. More than 42 blocks (two full rounds, ~126s) is
  highlighted only for elected witnesses; backups legitimately wait much longer.
- **Missed blocks** is the lifetime `total_missed`, not a recent count. It is
  labelled `Missed total` on the card and intentionally not warning-coloured:
  every long-running witness has a non-zero total. The Last block row carries
  the actionable signal.
- **HBD savings APR** is `hbd_interest_rate / 100`; the field is basis points, so
  800 is 8.00%. It is shown only when there is HBD in savings.

### Refresh

`refreshAll()` polls the chain, and also CoinGecko and the FX provider when the
market was last *attempted* more than a minute ago. The `busy` property is the OR
of all three loading flags, so the footer spinner and the disabled state cover
the whole operation rather than just the chain call. Using the attempt time
rather than the success time keeps repeated clicks from hammering CoinGecko
during an outage. The background timers remain independent; only a manual
refresh fans out.

### Rank lookup

The window in call 5 covers the top `rankWindow` by default. If the account is
not in it, a **binary search** runs over the vote-ordered list — one witness per
request, at most 20 steps, comparing `votes`.

### Input validation

The account name is normalised to lowercase, checked against
`/^[a-z][a-z0-9.-]{2,15}$/`, and JSON-escaped before it reaches a payload.
Settings that feed URLs (currency, RPC node) are either validated against a fixed
table or passed to `curl` as a single argv element, never through a shell.

## Reloading after edits

**Editing `Widget.qml` or `DesktopWidget.qml`** is enough:

```sh
dms ipc call plugin-scan reload hiveWitness
dms ipc call desktopWidget disable <instanceId>
dms ipc call desktopWidget enable <instanceId>
```

**Editing anything in `Logic/` needs a shell restart.** The plugin reload path
does not invalidate the engine's cached units for those files. The symptom is
silent: the top-level edits apply, the `Logic/` edits do not, and nothing errors.

```sh
systemctl --user restart dms.service
```

**Cost:** desktop widget position and size live in `SessionData`, which is
memory-only. `desktopWidgetInstances` in `settings.json` persists id, type, name,
enabled and config — **not** geometry. A restart snaps every desktop widget back
to its default spot. `minHeight` is the reliable lever on an existing instance,
since `widgetHeight` is `Math.max(minHeight, savedHeight)`.

## QML notes

- **A property name shadows an outer `id` inside an inline `Component { }`.**
  `HivePanel { hd: hd }` assigned **null** when nested in
  `popoutContent: Component { ... }`, so the popout rendered every label and no
  values while reporting nothing. The panel's property is therefore `logic`, and
  both hosts pass `logic: hd`.
- **No `root.` prefix inside inline `Component { }` blocks.** `root.fd` silently
  evaluates to `undefined` there, bindings get dropped, and the element draws
  blank with no error. Use bare names.
- **The data item's id is `hd`, not `data`.** `data` is `Item`'s reserved child
  property.
- **`closePopout` is passed as `closePopoutFn()`**, a function bound in the
  enclosing scope, for the same reason.

## Testing

`tests/logic.test.js` extracts the pure helper functions from the shipped
`Logic/HiveLogic.qml` with brace matching and runs them in a `vm` sandbox. This
keeps the tests honest: they exercise the real source rather than a copy.

```sh
npm test
```

The suite covers number parsing, UTC handling, formatting, the countdown and
series sampling. It also scans the tree for accidental personal defaults and
impersonating user agents.

For live data, a headless probe can instantiate the real `HiveLogic.qml`:

```qml
import "file:/path/to/hiveWitness/Logic"
ShellRoot { id: root
    HiveLogic { id: hd; account: "your-account"; currency: "usd" }
    Timer { running: true; repeat: true; interval: 500; property int n: 0
        onTriggered: { n++
            console.log("rate=" + hd.usdRate + " err='" + hd.fxErrorText
                        + "' price=" + hd.price + " valid=" + hd.valueValid)
            if (n >= 20) Qt.exit(0) } }
}
```

Point a copy of `Logic/HiveLogic.qml` at a `.invalid` host to simulate an outage.
`qmllint` and the Qt `qml` runtime are not enough here: `qml` refuses to run
headless and `qmllint` has no view of binding evaluation order, which is where
the FX bugs lived.

## Release checklist

1. Run `npm test`.
2. Run `qmllint` over every `.qml` file if a Qt toolchain is available.
3. Check the tree for personal data:

   ```sh
   grep -rniE '/home/|/tmp/|Mozilla/5\.0|api[_-]?key|secret|token|password' \
     --exclude-dir=.git --exclude=LICENSE .
   ```

   The only expected hits are documentation words, the optional
   `cgApiKey` setting, and the author line in `plugin.json`/`LICENSE`.
4. Update `CHANGELOG.md` and the version in `plugin.json`.
5. Keep `assets/screenshot.png` fresh and referenced from the README and
   `plugin.json` (`"screenshot": "..."`); regenerate it after large UI changes.
6. Commit with a clean history and push.
