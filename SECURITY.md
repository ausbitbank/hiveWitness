# Security policy

## Supported versions

The latest released version receives fixes. Security issues in older versions
should be resolved by upgrading.

## Reporting a vulnerability

Please use GitHub's **private vulnerability reporting** flow (Security →
Advisories → Report a vulnerability) instead of opening a public issue. Include
the version, a reproduction, and the impact you believe the issue has. You can
expect an acknowledgement within a few days.

## Scope

HIVE Witness is a local desktop plugin. It does not run a server, accept inbound
connections, or collect telemetry. The relevant surface is:

- **Settings handling** — the account name, RPC URL, currency and optional
  CoinGecko key are user-controlled.
- **Outbound requests** — made with `curl` using an argument array (no shell).
- **Optional CoinGecko key** — stored in plain text by DMS in
  `~/.config/dms/plugin_settings.json`, and visible in the `curl` process
  argument list while a request is in flight. This is a property of the DMS
  process API and the local settings store, not a server-side exposure. Leave
  the key blank if that trade-off is not acceptable.

No credentials, private keys or API keys are committed to this repository.
