## Why

Archiving `add-cswap-usage-connector` moved its requirements into the main specs. Ten of them have no Example, and three that have one are not linked from a test, although tests for all but one of these behaviours exist. Without the link, nobody can see from the spec which test guards a requirement. Issue: PsychQuantAgent/cswap-connector#3.

## What Changes

- Add an Example to nine requirements, with the values their existing tests already use, and mark those tests.
- Mark the tests of the three Examples that already exist.
- Record that the skill's propose-only rule has no executable check. The requirement also states that the rule covers commands that change a cswap setting, which the `cswap-switch` skill says since `cswap_settings` was added.

No source file under Sources changes.

## Non-Goals (optional)

- New behaviour in the binary, the hooks or the tools.
- New tests. Every Example describes what an existing test checks.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `cswap-reader`: Examples for the schema and timeout requirements
- `session-usage-context`: Examples for the window, stale-reading and fail-open requirements
- `switch-proposal`: Examples for the two hooks; the propose-only rule also covers commands that change a setting
- `usage-mcp-tools`: Examples for `cswap_usage` and `cswap_switch_preview`

## Impact

- Affected specs: `cswap-reader`, `session-usage-context`, `switch-proposal`, `usage-mcp-tools`
- Affected code:
  - Modified: Tests/CswapCoreTests/ReaderTests.swift, Tests/CswapCoreTests/SessionContextTests.swift, Tests/CswapCoreTests/RateLimitTests.swift, Tests/CswapCoreTests/MCPTests.swift
  - New: (none)
  - Removed: (none)
