# Changelog

All notable changes to this project are documented here. The format follows
[Keep a Changelog](https://keepachangelog.com/en/1.1.0/) and the project uses
[Semantic Versioning](https://semver.org/spec/v2.0.0.html).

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
