# cswap-reader Specification

## Purpose

The cswap reader is the only part of cswap-connector that runs cswap. It invokes cswap's read-only JSON commands, accepts only JSON contract version 1, and turns every failure into a single fail-open message so no other component has to handle cswap errors itself.

## Requirements

### Requirement: Reader invokes only read-only cswap commands

The reader SHALL invoke only `cswap list --json`, `cswap auto --once --dry-run --json` and `cswap config list --json`. The plugin MUST NOT invoke any other cswap command, including `cswap switch`, `cswap run`, `cswap add`, `cswap remove`, `cswap import`, `cswap threshold`, `cswap disable`, `cswap enable`, `cswap priority`, `cswap config set`, `cswap config unset`, or `cswap auto` without `--dry-run`.

#### Scenario: Source contains no state-changing invocation

- **WHEN** the plugin source is searched for cswap invocations
- **THEN** every invocation is `cswap list --json`, `cswap auto --once --dry-run --json` or `cswap config list --json`

##### Example: argument lists the source guard accepts and rejects

| Argument list in a source file | Guard |
| --- | --- |
| `["config", "list", "--json"]` | accepted |
| `["config", "set", "autoswitch.threshold", "80"]` | rejected |
| `["config", "unset", "autoswitch.threshold"]` | rejected |
| `["config"]` | rejected |
| `["switch", "2"]` | rejected |
| `["threshold", "2", "80"]` | rejected |
| `["disable", "2"]` | rejected |


<!-- @trace
source: idd-3-switch-settings-tool
updated: 2026-12-21
code:
  - README.md
  - Sources/CswapCore/AccountsBlock.swift
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Settings.swift
  - Sources/CswapCore/Tools.swift
  - Sources/cswap-connector/MCPServer.swift
  - Sources/cswap-connector/main.swift
  - Tests/CswapCoreTests/Fixtures/config_ok.json
  - Tests/CswapCoreTests/Fixtures/list_policies.json
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SettingsTests.swift
  - Tests/CswapCoreTests/SettingsToolTests.swift
  - plugins/cswap-connector/CLAUDE.md
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: Reader accepts only schemaVersion 1

The reader SHALL decode cswap's stdout as one JSON object and SHALL accept it only when its `schemaVersion` field equals 1. Any other value, or a missing field, MUST produce the failure `unsupported cswap JSON schemaVersion <value>; update cswap-connector`, where `<value>` is the received value or `missing`.

#### Scenario: Version mismatch is reported, not decoded

- **WHEN** cswap prints a JSON object with `schemaVersion` 2
- **THEN** the reader returns the failure `unsupported cswap JSON schemaVersion 2; update cswap-connector` and decodes no accounts


<!-- @trace
source: add-cswap-usage-connector
updated: 2026-12-21
code:
  - Makefile
  - Package.resolved
  - Package.swift
  - Sources/CswapCore/AccountsBlock.swift
  - Sources/CswapCore/CommandRunner.swift
  - Sources/CswapCore/Hooks.swift
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Tools.swift
  - Sources/cswap-connector/MCPServer.swift
  - Sources/cswap-connector/main.swift
  - Tests/CswapCoreTests/Fixtures/dryrun_blocked.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_noswitch.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_switch.jsonl
  - Tests/CswapCoreTests/Fixtures/list_ok.json
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/RateLimitTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SessionContextTests.swift
  - Tests/CswapCoreTests/Support.swift
  - plugins/cswap-connector/.mcp.json
  - plugins/cswap-connector/bin/cswap-connector-wrapper.sh
  - plugins/cswap-connector/hooks/.gitkeep
  - plugins/cswap-connector/hooks/hooks.json
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: Reader fails open with one message per failure

The reader SHALL map each failure to exactly one message and SHALL NOT raise or exit non-zero on behalf of a hook. The messages are fixed per condition.

#### Scenario: Each failure condition maps to its message

- **WHEN** the reader runs under one of the conditions below
- **THEN** it returns the listed message and no account data

##### Example: failure messages

| Condition | Message |
| --- | --- |
| `cswap` not on PATH | `cswap not found; install claude-swap to see account usage` |
| cswap prints `{"schemaVersion":1,"error":{"message":"lock busy"}}` and exits 1 | `cswap error: lock busy` |
| cswap exits 1 with no parsable JSON | `cswap error: exit code 1` |
| cswap does not finish within 5 seconds | `cswap did not answer within 5 s` |
| platform is not macOS | `unsupported platform` |


<!-- @trace
source: add-cswap-usage-connector
updated: 2026-12-21
code:
  - Makefile
  - Package.resolved
  - Package.swift
  - Sources/CswapCore/AccountsBlock.swift
  - Sources/CswapCore/CommandRunner.swift
  - Sources/CswapCore/Hooks.swift
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Tools.swift
  - Sources/cswap-connector/MCPServer.swift
  - Sources/cswap-connector/main.swift
  - Tests/CswapCoreTests/Fixtures/dryrun_blocked.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_noswitch.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_switch.jsonl
  - Tests/CswapCoreTests/Fixtures/list_ok.json
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/RateLimitTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SessionContextTests.swift
  - Tests/CswapCoreTests/Support.swift
  - plugins/cswap-connector/.mcp.json
  - plugins/cswap-connector/bin/cswap-connector-wrapper.sh
  - plugins/cswap-connector/hooks/.gitkeep
  - plugins/cswap-connector/hooks/hooks.json
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: Reader bounds every cswap call by a timeout

The reader SHALL terminate a cswap process that has not exited within 5 seconds and SHALL report the timeout failure. It MUST NOT leave the child process running after it returns.

#### Scenario: Slow cswap is terminated

- **WHEN** a cswap call has not exited after 5 seconds
- **THEN** the reader terminates the process and returns `cswap did not answer within 5 s`


<!-- @trace
source: add-cswap-usage-connector
updated: 2026-12-21
code:
  - Makefile
  - Package.resolved
  - Package.swift
  - Sources/CswapCore/AccountsBlock.swift
  - Sources/CswapCore/CommandRunner.swift
  - Sources/CswapCore/Hooks.swift
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Tools.swift
  - Sources/cswap-connector/MCPServer.swift
  - Sources/cswap-connector/main.swift
  - Tests/CswapCoreTests/Fixtures/dryrun_blocked.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_noswitch.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_switch.jsonl
  - Tests/CswapCoreTests/Fixtures/list_ok.json
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/RateLimitTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SessionContextTests.swift
  - Tests/CswapCoreTests/Support.swift
  - plugins/cswap-connector/.mcp.json
  - plugins/cswap-connector/bin/cswap-connector-wrapper.sh
  - plugins/cswap-connector/hooks/.gitkeep
  - plugins/cswap-connector/hooks/hooks.json
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: Reader decodes the dry-run outcome

For `cswap auto --once --dry-run --json`, the reader SHALL return one of three outcomes: `switch` with the target account's `number` and `email` and the event's `trigger`, when cswap emits a `switch` event; `blocked`, when the process exits with code 3; or `no-switch` with cswap's `reason`, otherwise on exit code 2.

#### Scenario: Dry-run outcome mapping

- **WHEN** the dry-run tick finishes
- **THEN** the reader returns the outcome mapped from the event and exit code

##### Example: outcomes

| cswap output | Exit code | Outcome |
| --- | --- | --- |
| `switch` event, `to` = {number 2, email "b@example.com"}, trigger "at-limit" | 0 | switch → #2 b@example.com (at-limit) |
| `no-switch` event, reason "below-threshold" | 2 | no-switch (below-threshold) |
| no event | 3 | blocked |

<!-- @trace
source: add-cswap-usage-connector
updated: 2026-12-21
code:
  - Makefile
  - Package.resolved
  - Package.swift
  - Sources/CswapCore/AccountsBlock.swift
  - Sources/CswapCore/CommandRunner.swift
  - Sources/CswapCore/Hooks.swift
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Tools.swift
  - Sources/cswap-connector/MCPServer.swift
  - Sources/cswap-connector/main.swift
  - Tests/CswapCoreTests/Fixtures/dryrun_blocked.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_noswitch.jsonl
  - Tests/CswapCoreTests/Fixtures/dryrun_switch.jsonl
  - Tests/CswapCoreTests/Fixtures/list_ok.json
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/RateLimitTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SessionContextTests.swift
  - Tests/CswapCoreTests/Support.swift
  - plugins/cswap-connector/.mcp.json
  - plugins/cswap-connector/bin/cswap-connector-wrapper.sh
  - plugins/cswap-connector/hooks/.gitkeep
  - plugins/cswap-connector/hooks/hooks.json
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: Reader decodes the switch settings

For `cswap config list --json`, the reader SHALL return the entries whose key starts with `autoswitch.`, in cswap's order, each with its key, its value unchanged, and whether it is set. The value SHALL be accepted as any JSON type, including null. The reader MUST NOT return the payload's `path`, its `unrecognized` list, or any other key. When the payload has no readable `settings` array, the reader SHALL return the failure `cswap error: output had no settings`. The schema, timeout and failure rules of the other invocations SHALL apply.

#### Scenario: Only the switch settings are returned

- **WHEN** `cswap config list --json` succeeds with `autoswitch.*` entries and other entries
- **THEN** the reader returns only the `autoswitch.*` entries, with their values and set flags unchanged

##### Example: mixed value types

- **GIVEN** the entries `autoswitch.threshold` = 80.0 (set), `autoswitch.weeklyThreshold` = null (default), `autoswitch.strategy` = "best" (default), `autoswitch.includeApiKeyAccounts` = false (default), `ui.theme` = "auto" (default)
- **WHEN** the reader decodes the payload
- **THEN** it returns the first four entries in that order, with a number, null, a string and a boolean as values, and does not return `ui.theme`

##### Example: settings failures

| cswap output | Exit code | Failure |
| --- | --- | --- |
| `{"schemaVersion":1}` | 0 | `cswap error: output had no settings` |
| `{"schemaVersion":2,"settings":[]}` | 0 | `unsupported cswap JSON schemaVersion 2; update cswap-connector` |
| `{"schemaVersion":1,"error":{"message":"bad settings file"}}` | 1 | `cswap error: bad settings file` |
| no JSON | 2 | `cswap error: exit code 2` |


<!-- @trace
source: idd-3-switch-settings-tool
updated: 2026-12-21
code:
  - README.md
  - Sources/CswapCore/AccountsBlock.swift
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Settings.swift
  - Sources/CswapCore/Tools.swift
  - Sources/cswap-connector/MCPServer.swift
  - Sources/cswap-connector/main.swift
  - Tests/CswapCoreTests/Fixtures/config_ok.json
  - Tests/CswapCoreTests/Fixtures/list_policies.json
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SettingsTests.swift
  - Tests/CswapCoreTests/SettingsToolTests.swift
  - plugins/cswap-connector/CLAUDE.md
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: Reader decodes each account's own switch settings

For each account of `cswap list --json`, the reader SHALL return the account's own `threshold` when cswap reports one and no threshold otherwise, and SHALL treat an account as disabled only when cswap reports `disabled` as true.

#### Scenario: Accounts with and without settings of their own

- **WHEN** one account row has `threshold`, one has `disabled` true, and one has neither key
- **THEN** the reader returns a threshold only for the first, marks only the second as disabled, and returns the third with neither

##### Example: three accounts

| Account row | Threshold | Disabled |
| --- | --- | --- |
| #1 with `"threshold": 70` | 70 | no |
| #2 with `"disabled": true` | none | yes |
| #3 with neither key | none | no |

<!-- @trace
source: idd-3-switch-settings-tool
updated: 2026-12-21
code:
  - README.md
  - Sources/CswapCore/AccountsBlock.swift
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Settings.swift
  - Sources/CswapCore/Tools.swift
  - Sources/cswap-connector/MCPServer.swift
  - Sources/cswap-connector/main.swift
  - Tests/CswapCoreTests/Fixtures/config_ok.json
  - Tests/CswapCoreTests/Fixtures/list_policies.json
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SettingsTests.swift
  - Tests/CswapCoreTests/SettingsToolTests.swift
  - plugins/cswap-connector/CLAUDE.md
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->