# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

### Added

- **`cswap_settings`** (#3), a third read-only MCP tool. It shows cswap's own auto-switch settings, each marked as set or default, each account's own threshold, and which accounts are disabled. The `cswap-switch` skill says how to read them, and that Claude changes one only after you agree.

### Changed

- Line breaks and control characters in cswap's error messages are shown as `\uXXXX`, so that every failure stays on one line (#3).
