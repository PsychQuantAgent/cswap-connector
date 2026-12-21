# usage-mcp-tools Specification

## Purpose

cswap-connector runs a stdio MCP server so Claude can check account quota and cswap's proposed switch target in the middle of a session. The server is read-only: it has no tool that switches accounts.

## Requirements

### Requirement: cswap_usage returns the accounts block and decoded data

`cswap_usage` SHALL return two text content items: first the same `cswap accounts` block that SessionStart injects, then a JSON array with one object per account holding `number`, `email`, `active`, `plan` and its windows.

#### Scenario: Usage tool on a working cswap

- **WHEN** Claude calls `cswap_usage` and `cswap list --json` succeeds
- **THEN** the first content item starts with `cswap accounts` and the second parses as a JSON array whose length equals the number of accounts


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
### Requirement: cswap_switch_preview reports cswap's own choice

`cswap_switch_preview` SHALL return the reader's dry-run outcome. A `switch` result SHALL end with the commands `cswap switch <email>` and `cswap run <email>`, and with the sentence `Switching happens only after the user agrees.`

#### Scenario: Preview proposes without switching

- **WHEN** the dry-run outcome is `switch` to account 2 `b@example.com`
- **THEN** the tool result names account 2, contains `cswap switch b@example.com` and `cswap run b@example.com`, and the active account in `cswap list --json` is unchanged afterwards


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
### Requirement: Tool failures are reported as tool errors

On a reader failure, every tool SHALL return a result with `isError` true whose text is `cswap-connector: <reader message>`, and the server SHALL keep running. When a tool needs more than one cswap call and one of them fails, the result SHALL hold only that failure and no data from the other call.

#### Scenario: Schema mismatch during a session

- **WHEN** Claude calls `cswap_usage` and cswap reports `schemaVersion` 2
- **THEN** the result has `isError` true with text `cswap-connector: unsupported cswap JSON schemaVersion 2; update cswap-connector`, and a later `tools/list` still answers

#### Scenario: One of two calls fails

- **WHEN** Claude calls `cswap_settings` and one of its two cswap calls fails
- **THEN** the result has `isError` true, holds one text item with that failure, and holds no settings and no accounts

##### Example: settings tool with one failing call

| `cswap config list --json` | `cswap list --json` | Result text |
| --- | --- | --- |
| succeeds | `{"schemaVersion":1,"error":{"message":"lock busy"}}`, exit 1 | `cswap-connector: cswap error: lock busy` |
| `{"schemaVersion":1,"error":{"message":"bad settings file"}}`, exit 1 | succeeds | `cswap-connector: cswap error: bad settings file` |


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
### Requirement: MCP server exposes only its read-only tools

The plugin SHALL declare a stdio MCP server named `cswap` that lists exactly three tools, `cswap_usage`, `cswap_switch_preview` and `cswap_settings`. No tool SHALL require input. The server MUST NOT expose any tool that changes cswap or Claude Code state.

#### Scenario: Tool list

- **WHEN** a client calls `tools/list` on the server
- **THEN** the result contains exactly the tools `cswap_usage`, `cswap_switch_preview` and `cswap_settings`

##### Example: exact tool list

- **GIVEN** a running server
- **WHEN** the client sends `tools/list`
- **THEN** the result has 3 tools, their names are `cswap_usage`, `cswap_switch_preview` and `cswap_settings`, and none has a required input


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
### Requirement: cswap_settings reports the switch settings as cswap reports them

`cswap_settings` SHALL return two text content items. The first SHALL start with the line `cswap switch settings`, followed by one line per `autoswitch.*` setting with its value (`none` for null) and `(set)` or `(default)`, then the line `accounts`, then one line per account that shows its own threshold and `disabled`, each only when it applies, or `no settings of its own` when neither does, and SHALL end with the line `cswap does not report whether auto-switch is running.` The second SHALL be a JSON object with `settings` (`key`, `value`, `isSet`) and `accounts` (`number`, `email`, `active`, `threshold`, `disabled`), with `threshold` null for an account without one. The tool MUST NOT state which switch line applies to an account, and MUST NOT return the path of cswap's settings file.

#### Scenario: Settings and account policies are listed

- **WHEN** Claude calls `cswap_settings` and both cswap calls succeed
- **THEN** the first item lists every `autoswitch.*` setting and every account, and the second item parses as a JSON object with the same settings and accounts

##### Example: one threshold set, one account with its own line, one disabled

- **GIVEN** `autoswitch.threshold` = 80.0 (set), `autoswitch.weeklyThreshold` = null (default), account 1 `a@example.com` with its own threshold 70, account 2 `b@example.com` disabled, account 3 `c@example.com` active with neither
- **WHEN** Claude calls `cswap_settings`
- **THEN** the first item contains the lines `autoswitch.threshold: 80 (set)`, `autoswitch.weeklyThreshold: none (default)`, `- 1 a@example.com · own threshold 70`, `- 2 b@example.com · disabled` and `* 3 c@example.com (active) · no settings of its own`, and neither item contains the settings file's path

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