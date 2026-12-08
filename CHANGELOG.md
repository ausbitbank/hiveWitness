# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.8.0] - 2026-12-08

### Added

- Powerdown end date alongside the cycle count.
- Absolute display-currency change beside the 24h percentage.
- Stale-data detection: the footer shows relative fetch ages and turns
  warning-coloured after two refresh windows, and the status drops `live`.
- Configurable cooldown between rank-change alerts; missed-block alerts are not
  held back.

### Changed

- The footer uses relative ages instead of clock times.
- The screenshot was regenerated for the new pill and powerdown line.

## [2.7.0] - 2026-12-08

### Added

- A single daemon surface that owns polling, notifications and the persisted
  alert baselines.
- Shared runtime state through plugin global vars, with a debounced snapshot and
  a `refreshTick` request channel.
- Daemon IPC: `dms ipc call hiveWitness status` and `... refresh`.

### Changed

- The bar and desktop are now consumers of the daemon's snapshot instead of
  each running its own timers and `curl` processes.
- Alert baselines and notification delivery moved to the daemon, so multiple
  surfaces cannot duplicate an event.
- `plugin.json` declares the daemon component and capability.

## [2.6.0] - 2026-12-08

### Added

- Banksia links: the account handle and footer link open the account page, and
  the rank badge opens the witness page.
- Explorer setting (`explorerBase`) with `https://banksia.io` as the default;
  non-http(s) values fall back to it.
- Witness health: elected or backup role from the live schedule, time
  since the last signed block, and a highlighted late block for elected
  witnesses.
- HBD savings APR from the chain's `hbd_interest_rate`, shown in the Savings row
  label when there is HBD in savings.
- A setup card for fresh installs and a footer gear that open this plugin's
  settings tab directly.
- Optional fallback RPC node, tried once when the primary fails; the rank search
  follows the node that actually served the poll.
- Opt-in missed-block and rank-change notifications through `dms notify`, with
  baselines persisted per account across shell restarts.
- Offline tests for explorer URLs, RPC URLs, notification flags and tracking,
  chain age, witness role, block gaps, APR conversion and bar-pill selection.
- A rendered screenshot in `assets/screenshot.png`, referenced from the README
  and plugin manifest.
- A "Send a test notification" link in the settings panel.

### Changed

- The account line now includes the witness role and names the Hive Power share
  (`@name · elected · n.n% of HP`).
- Savings and Last block are their own rows; `popoutHeight`, `defaultHeight` and
  `minHeight` grew by two lines.
- Large balance amounts compact above 10,000 so the Savings row cannot lose its
  second asset or APR label, and the footer buttons use a higher-contrast ghost
  style.
- The bar-pill selection rule moved into `HiveLogic` so both pills and the tests
  share it.
- The footer shows chain freshness as an age (`chain 12s ago`) rather than a full
  timestamp.
- Icons use `DIcon` from `qs.DCommon.Widgets` (the DMS 2.0 rename), so the plugin
  now requires DMS `>=2.0.0`.
- Powerdown labels HIVE consistently.

### Fixed

- Non-witness accounts now honour the value bar modes instead of always showing
  the account name.
- The sparkline now always includes the newest sample, so the chart endpoint
  matches the current price.
- An unresolved witness rank reads `—` instead of the impossible `> <total>`.
- Changing the CoinGecko key triggers a market refresh instead of waiting for the
  next slow poll.
- The footer refresh now updates the chain, market series and FX rate together,
  with the market side held to one attempt a minute to respect CoinGecko's
  keyless rate limit, and the spinner covers all three.

## [2.5.0] - 2026-11-06

First public release.

### Added

- DankBar pill and desktop card for Hive witness rank, votes, stake, missed
  blocks and powerdown.
- Portfolio value in USD, AUD, NZD, CAD, GBP or EUR, with ECB reference rates and
  a fallback FX provider.
- Interactive 7-day HIVE price sparkline with 24h and 7d movement.
- Binary-search rank lookup for accounts outside the fetched witness window.
- Optional CoinGecko demo key setting.
- Offline logic tests and contributor documentation.

### Changed

- The account setting is now empty by default; a fresh install prompts for an
  account instead of displaying a hard-coded one.
- Requests identify the plugin with a descriptive user agent.
- The refresh interval is consistently floored at 5 minutes.

### Fixed

- Account names are validated and normalised before reaching a JSON payload.
- Removed machine-specific and account-specific detail from the documentation.
