## MODIFIED Requirements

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

## ADDED Requirements

### Requirement: MCP server exposes only its read-only tools

The plugin SHALL declare a stdio MCP server named `cswap` that lists exactly three tools, `cswap_usage`, `cswap_switch_preview` and `cswap_settings`. No tool SHALL require input. The server MUST NOT expose any tool that changes cswap or Claude Code state.

#### Scenario: Tool list

- **WHEN** a client calls `tools/list` on the server
- **THEN** the result contains exactly the tools `cswap_usage`, `cswap_switch_preview` and `cswap_settings`

##### Example: exact tool list

- **GIVEN** a running server
- **WHEN** the client sends `tools/list`
- **THEN** the result has 3 tools, their names are `cswap_usage`, `cswap_switch_preview` and `cswap_settings`, and none has a required input

### Requirement: cswap_settings reports the switch settings as cswap reports them

`cswap_settings` SHALL return two text content items. The first SHALL start with the line `cswap switch settings`, followed by one line per `autoswitch.*` setting with its value (`none` for null) and `(set)` or `(default)`, then the line `accounts`, then one line per account that shows its own threshold and `disabled`, each only when it applies, or `no settings of its own` when neither does, and SHALL end with the line `cswap does not report whether auto-switch is running.` The second SHALL be a JSON object with `settings` (`key`, `value`, `isSet`) and `accounts` (`number`, `email`, `active`, `threshold`, `disabled`), with `threshold` null for an account without one. The tool MUST NOT state which switch line applies to an account, and MUST NOT return the path of cswap's settings file.

#### Scenario: Settings and account policies are listed

- **WHEN** Claude calls `cswap_settings` and both cswap calls succeed
- **THEN** the first item lists every `autoswitch.*` setting and every account, and the second item parses as a JSON object with the same settings and accounts

##### Example: one threshold set, one account with its own line, one disabled

- **GIVEN** `autoswitch.threshold` = 80.0 (set), `autoswitch.weeklyThreshold` = null (default), account 1 `a@example.com` with its own threshold 70, account 2 `b@example.com` disabled, account 3 `c@example.com` active with neither
- **WHEN** Claude calls `cswap_settings`
- **THEN** the first item contains the lines `autoswitch.threshold: 80 (set)`, `autoswitch.weeklyThreshold: none (default)`, `- 1 a@example.com · own threshold 70`, `- 2 b@example.com · disabled` and `* 3 c@example.com (active) · no settings of its own`, and neither item contains the settings file's path

## REMOVED Requirements

### Requirement: MCP server exposes exactly two read-only tools

**Reason**: The server now lists three tools, so the name and the count no longer hold. Replaced by the requirement "MCP server exposes only its read-only tools", which keeps the ban on tools that change state.

**Migration**: None. `cswap_usage` and `cswap_switch_preview` keep their names, inputs and output.
