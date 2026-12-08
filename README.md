# HIVE Witness for DankMaterialShell

A DankBar widget and desktop card that tracks a Hive account's witness standing:
rank, votes, Hive Power stake, delegation, missed blocks and the powerdown
countdown, plus an off-chain portfolio value and a 7-day price sparkline.

The bar pill shows the figures at a glance; clicking it opens the full card.

![HIVE Witness panel](assets/screenshot.png)

## Features

- **Witness standing** — rank, total votes and share of total Hive Power, with a
  binary-search fallback for accounts outside the fetched window.
- **Witness health** — elected or backup role from the live schedule, time
  since the last signed block, and the cumulative missed-block count. A late
  block is highlighted for elected witnesses.
- **Stake and balances** — liquid HIVE/HBD, savings with the chain's HBD savings
  APR, staked HP and delegation.
- **Powerdown** — the next weekly drip, a live countdown, cycles left and the
  date of the final drip, rather than an inflated whole-schedule total.
- **Portfolio value** — priced from CoinGecko, with the node's own HBD ticker as a
  fallback, in USD, AUD, NZD, CAD, GBP or EUR.
- **24h move** — both the absolute change in your display currency and the
  percentage, weighted by exposure.
- **7-day chart** — a compact interactive sparkline with hover values and a 7d
  change pill.
- **Freshness** — the footer shows relative fetch ages and turns warning-coloured
  when chain or market data is older than two refresh intervals.
- **Banksia links** — the account name, rank badge and footer link open the
  account or witness page on [`banksia.io`](https://banksia.io), so the widget
  is a jumping-off point rather than a dead end. The explorer is configurable.
- **Settings shortcut** — a gear in the footer opens this plugin's settings tab
  directly; a fresh install shows a setup card with the same button. The refresh
  button updates the chain, and market/FX when they are more than a minute old,
  spinning until the active requests have settled.
- **RPC failover** — an optional second Hive node is tried once if the primary
  fails; the footer says `fallback` when it served the data.
- **Alerts** — opt-in missed-block and rank-change notifications through
  `dms notify`, emitted once by the plugin daemon regardless of how many
  surfaces are open.
- **Non-witness accounts** still show balances, stake and — in the value bar
  modes — portfolio value; witness-only rows read `—` instead of inventing
  numbers.
- **One daemon, two surfaces** — a single daemon polls the chain and market
  once, then publishes a snapshot that the bar and desktop both render. Enabling
  both surfaces never doubles requests, and alerts have one owner.
- **Two surfaces, one layout** — the popout and the desktop card render the
  same `Logic/HivePanel.qml`, so they cannot drift apart.

## Requirements

- DankMaterialShell `>= 2.0.0`
- `curl` on `PATH`
- Any supported compositor

## Installation

### From source

Clone the repository into your DMS plugins directory. The usual locations are
`~/.config/dms/plugins/` or `~/.config/DankMaterialShell/plugins/` depending on
your setup:

```sh
git clone https://github.com/ausbitbank/hiveWitness.git \
  ~/.config/dms/plugins/hiveWitness
```

Then ask DMS to rescan plugins:

```sh
dms ipc call plugin-scan reload hiveWitness
```

If the plugin was already enabled and the new code does not appear, restart the
shell:

```sh
systemctl --user restart dms.service
```

Enable **HIVE Witness** in Settings → Plugins, then set your Hive account in the
plugin settings. A fresh install shows **No account set** until you do.

## Configuration

| Setting | Default | Notes |
|---|---|---|
| Account | *(empty)* | The Hive account to display. Required. |
| RPC node | `https://api.hive.blog` | Any Hive JSON-RPC endpoint. |
| Fallback RPC node | *(empty)* | Optional node tried once if the primary fails. |
| Explorer | `https://banksia.io` | Where account and witness links open. |
| Refresh interval | 15 min | 5–180 minutes. |
| Rank window | 50 | 10–1000 witnesses fetched in the main call. |
| Bar pill contents | Rank · votes | See below. |
| Missed-block alerts | Off | Notify when the lifetime missed count rises. |
| Rank-change alerts | Off | Notify when the witness rank moves. |
| Rank alert cooldown | 30 min | Minimum gap between rank alerts; 0 disables. |
| Display currency | USD | USD, AUD, NZD, CAD, GBP, EUR. |
| Market refresh | 15 min | 10–180 minutes. CoinGecko's keyless endpoint is rate limited. |
| CoinGecko API key | *(empty)* | Optional demo key; raises the CoinGecko rate limit. |

### Bar pill contents

| Mode | Horizontal bar | Vertical bar |
|---|---|---|
| `rank_votes` | `#42 · 1.23M` | `#42` |
| `rank_value` | `#42 · $12.3K` | `#42` |
| `rank` | `#42` | `#42` |
| `value` | `$12.3K` | `$12.3K` |

The popout and desktop card always show every figure; this setting only affects
the bar.

## Banksia links

The card links out to [Banksia](https://banksia.io), a Hive block explorer, so a
figure that prompts a question has somewhere to go:

| Click | Opens |
|---|---|
| Account handle (`@name`) | `https://banksia.io/@name` |
| Rank badge (witnesses only) | `https://banksia.io/witness/name` |
| `Banksia` footer link (or the configured host) | `https://banksia.io/@name` |

The **Explorer** setting changes the base. Any explorer that keeps the same
`/@name` and `/witness/name` routes works; an invalid or non-`http(s)` value
falls back to Banksia. Opening a link hands the URL to your default browser —
the plugin itself sends nothing extra.

## RPC failover and alerts

Set a **Fallback RPC node** and it is tried once whenever the primary fails with a
connection error, bad JSON or an RPC error. Each poll makes at most one retry; if
both fail, the footer reads `fallback: <reason>`. A successful fallback poll says
`fallback` in the status line, and the rank lookup follows the node that actually
served the data. URLs are validated as `http(s)` before they reach `curl`.

**Missed-block** and **rank-change** alerts are opt-in. Baselines are stored in
DMS plugin state, keyed by account, so alerts survive a shell restart; a fresh
install records a baseline on its first poll instead of inventing a move. Rank
alerts need both the old and new rank, so an unresolved search cannot invent a
move. Alerts are emitted once by the plugin daemon, regardless of how many bars
or desktop cards are open. They are delivered with `dms notify` and never leave
the machine. Alerts are evaluated on the chain refresh interval, so a shorter
interval makes them timelier. Rank alerts also honour a configurable cooldown;
missed-block alerts are never held back.

## How the numbers are calculated

- **Votes and Hive Power** both arrive from the chain as VESTS and are converted
  with `total_vesting_fund_hive / total_vesting_shares`, the node's own
  HP-per-VEST rate.
- **Rank** comes from the fetched vote-ordered window. If the account is outside
  it, a bounded binary search over the same list finds the true position.
- **Role** comes from `get_witness_schedule`: the top `max_voted_witnesses` are
  elected and everyone else is a backup. The 21st slot is a standby chosen per
  round, so it is not inferred from rank. The limit is read from the node rather
  than hard-coded.
- **Last block** is `head_block_number − last_confirmed_block_num` from the same
  poll, at Hive's three seconds per block. More than two full 21-block rounds
  (about two minutes) without a block is highlighted for an elected witness;
  backups go long stretches between blocks by design and are never flagged.
- **Missed blocks** is the witness record's cumulative `total_missed`, not a
  recent-window count; it is shown as `Missed total` and is deliberately not
  coloured as a warning, since every long-running witness has a non-zero total.
- **HBD savings APR** is `hbd_interest_rate ÷ 100` (basis points to percent),
  shown only when there is HBD in savings. It is the chain's current consensus
  rate, not a projection of future payments.
- **Staked HP** is `vesting_shares − delegated_vesting_shares +
  received_vesting_shares`.
- **Powerdown** shows one cycle: Hive withdraws once a week at exactly
  `vesting_withdraw_rate`, so that rate is what lands next. The countdown targets
  `next_vesting_withdrawal`; the remaining schedule is shown as cycles left and
  the final drip date, `(cycles left − 1) × 7 days` after the next one (UTC).
- **Portfolio value** is the HIVE side (liquid, savings, rewards, vesting balance
  and Hive Power) priced at the market rate, plus the HBD side at the dollar peg.
- **24h movement** is the 24-hour *price* move applied to your current balances,
  weighted by exposure. The pill shows both the absolute display-currency change
  and the percentage. It is not a portfolio delta: it cannot see deposits,
  withdrawals or the powerdown drip, since Hive cannot report a historical
  balance at a past block.
- **7d movement** is the plain price change across the sparkline window.
- **Freshness** is the age since the last successful fetch. Chain data is stale
  after two refresh intervals (minimum 15 minutes) and market data after two
  market intervals (minimum 30 minutes); the footer turns warning-coloured and
  the status drops the `live` prefix.
- Timestamps returned without a zone suffix are treated as UTC.

## Data sources and privacy

The plugin talks only to these public endpoints:

| Purpose | Endpoint |
|---|---|
| Witness record, balances, chain constants | `https://api.hive.blog` (configurable), then the optional fallback |
| HIVE price and 7-day series | `https://api.coingecko.com` |
| USD FX rates (primary) | `https://api.frankfurter.dev` |
| USD FX rates (fallback) | `https://open.er-api.com` |

- **No telemetry, analytics or tracking.** The only account queried is the one
  you configure, and only public on-chain data is requested.
- **The fallback node is optional.** If configured, the same public queries go to
  it only when the primary fails.
- **Alerts stay local.** They are sent through `dms notify`; notification content
  does not leave the machine.
- **Explorer links are opt-in.** The plugin never calls Banksia itself; clicking
  a link hands the URL to your browser.
- **Settings stay local**, in DMS's plugin settings store.
- **The optional CoinGecko key** is stored in plain text by DMS in
  `~/.config/dms/plugin_settings.json`, and is visible to local processes in the
  `curl` argument list while a request is running. Leave it blank unless you
  need the higher rate limit. The key is sanitised, sent only to CoinGecko as the
  `x-cg-demo-api-key` header, and never placed in a URL.
- The plugin uses `curl` for HTTP because that is the supported DMS process
  interface. Requests are launched with an argument array, not a shell, so
  settings cannot inject commands.

## Development

Architecture notes, QML gotchas and the release checklist live in
[`docs/DEVELOPMENT.md`](docs/DEVELOPMENT.md).

Run the logic tests (Node.js 18+, no dependencies):

```sh
npm test
```

CI runs the same suite on every push and pull request.

The daemon can be inspected from a terminal:

```sh
dms ipc call hiveWitness status
dms ipc call hiveWitness refresh
```

## License

MIT — see [`LICENSE`](LICENSE).

The Hive name and logo belong to the Hive community and are used here only to
identify the network this plugin reads from. This project is not affiliated with
or endorsed by Hive or DankMaterialShell.
