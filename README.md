# HIVE Witness for DankMaterialShell

A DankBar widget and desktop card that tracks a Hive account's witness standing:
rank, votes, Hive Power stake, delegation, missed blocks and the powerdown
countdown, plus an off-chain portfolio value and a 7-day price sparkline.

The bar pill shows the figures at a glance; clicking it opens the full card.

## Features

- **Witness standing** — rank, total votes, share of the vesting pool and missed
  blocks, with a binary-search fallback for accounts outside the fetched window.
- **Stake and balances** — liquid HIVE/HBD, savings, staked HP and delegation.
- **Powerdown** — the next weekly drip, a live countdown and the number of cycles
  left, rather than an inflated whole-schedule total.
- **Portfolio value** — priced from CoinGecko, with the node's own HBD ticker as a
  fallback, in USD, AUD, NZD, CAD, GBP or EUR.
- **7-day chart** — a compact interactive sparkline with hover values and a 7d
  change pill.
- **Non-witness accounts** still show balances and stake; witness-only rows read
  `—` instead of inventing numbers.
- **Two surfaces, one data layer** — the popout and the desktop card render the
  same `Logic/HivePanel.qml`, so they cannot drift apart.

## Requirements

- DankMaterialShell `>= 1.2.0`
- `curl` on `PATH`
- Any supported compositor

## Installation

### From source

Clone the repository into your DMS plugins directory. The usual locations are
`~/.config/dms/plugins/` or `~/.config/DankMaterialShell/plugins/` depending on
your setup:

```sh
git clone https://github.com/YOUR_USERNAME/hiveWitness.git \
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
| Refresh interval | 15 min | 5–180 minutes. |
| Rank window | 50 | 10–1000 witnesses fetched in the main call. |
| Bar pill contents | Rank · votes | See below. |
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

## How the numbers are calculated

- **Votes and Hive Power** both arrive from the chain as VESTS and are converted
  with `total_vesting_fund_hive / total_vesting_shares`, the node's own
  HP-per-VEST rate.
- **Rank** comes from the fetched vote-ordered window. If the account is outside
  it, a bounded binary search over the same list finds the true position.
- **Staked HP** is `vesting_shares − delegated_vesting_shares +
  received_vesting_shares`.
- **Powerdown** shows one cycle: Hive withdraws once a week at exactly
  `vesting_withdraw_rate`, so that rate is what lands next. The countdown targets
  `next_vesting_withdrawal`; the remaining schedule is shown as cycles left.
- **Portfolio value** is the HIVE side (liquid, savings, rewards, vesting balance
  and Hive Power) priced at the market rate, plus the HBD side at the dollar peg.
- **24h movement** is the 24-hour *price* move applied to your current balances,
  weighted by exposure. It is not a portfolio delta: it cannot see deposits,
  withdrawals or the powerdown drip, since Hive cannot report a historical
  balance at a past block.
- **7d movement** is the plain price change across the sparkline window.
- Timestamps returned without a zone suffix are treated as UTC.

## Data sources and privacy

The plugin talks only to these public endpoints:

| Purpose | Endpoint |
|---|---|
| Witness record, balances, chain constants | `https://api.hive.blog` (configurable) |
| HIVE price and 7-day series | `https://api.coingecko.com` |
| USD FX rates (primary) | `https://api.frankfurter.dev` |
| USD FX rates (fallback) | `https://open.er-api.com` |

- **No telemetry, analytics or tracking.** The only account queried is the one
  you configure, and only public on-chain data is requested.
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

## License

MIT — see [`LICENSE`](LICENSE).

The Hive name and logo belong to the Hive community and are used here only to
identify the network this plugin reads from. This project is not affiliated with
or endorsed by Hive or DankMaterialShell.
