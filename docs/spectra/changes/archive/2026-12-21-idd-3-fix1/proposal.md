## Why

The first verify round of PsychQuantAgent/cswap-connector#3 found defects in the new settings path: large integers lose precision, a setting on an account that has an unexpected type fails the whole account list, a line break splits an entry over two lines, and the guard for read-only calls checks spellings instead of the calls. It also found examples whose tests check less than the example says.

## What Changes

- The reader can run only a member of a closed list of three calls.
- Settings and account values keep 64-bit integers exactly; an unexpected type or an unrelated row no longer fails a report.
- Text that comes from cswap stays on one line in the text item and in failure messages.
- The ban on the settings file's path is stated for successful results, because a failure passes on cswap's own message.
- A second call is not made after a failed one; this was already so and is now stated.
- The skill names the read-only commands to use when an older binary does not have `cswap_settings`, and a test reads the skill file.

## Non-Goals (optional)

- A `schemaVersion` that is not an integer: it was reported wrongly before this issue and is tracked separately.
- A version bump or a release.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `cswap-reader`: closed list of calls, one-line messages, exact integers, tolerant account settings
- `switch-proposal`: the skill's content has an executable check and names the fallback commands
- `usage-mcp-tools`: one line per entry, the scope of the path ban, no call after a failed one

## Impact

- Affected specs: `cswap-reader`, `switch-proposal`, `usage-mcp-tools`
- Affected code:
  - Modified: Sources/CswapCore/Reader.swift, Sources/CswapCore/Models.swift, Sources/CswapCore/Settings.swift, Tests/CswapCoreTests/ReaderTests.swift, Tests/CswapCoreTests/SettingsTests.swift, Tests/CswapCoreTests/SettingsToolTests.swift, Tests/CswapCoreTests/MCPTests.swift, Tests/CswapCoreTests/RateLimitTests.swift, Tests/CswapCoreTests/SessionContextTests.swift, README.md, plugins/cswap-connector/skills/cswap-switch/SKILL.md
  - New: Tests/CswapCoreTests/SkillTests.swift
  - Removed: (none)
