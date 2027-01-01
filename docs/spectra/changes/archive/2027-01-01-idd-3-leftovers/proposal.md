## Why

`cswap_settings` was finished with #3. Its second verify round left small points open.

## What Changes

- Integers from 2^63 to 2^64 - 1 are exact
- A control character above U+FFFF has the form that JSON uses
- The specs say how values in lists and objects are shown
- Tests: a late reply fails, an item without text fails, both failures of a session are checked in sequence, an empty input fits the schemas

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `cswap-reader`: large integers
- `usage-mcp-tools`: control characters

## Impact

- Affected specs: cswap-reader, usage-mcp-tools
- Affected code:
  - Modified: Sources/CswapCore/Settings.swift, Tests/CswapCoreTests/MCPTests.swift, Tests/CswapCoreTests/SettingsTests.swift, Tests/CswapCoreTests/RateLimitTests.swift, Tests/CswapCoreTests/QueueToolsTests.swift, CHANGELOG.md
