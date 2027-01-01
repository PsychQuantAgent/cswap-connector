# cswap-reader Specification

## Purpose

The cswap reader is the only part of cswap-connector that runs cswap. It invokes cswap's read-only JSON commands, accepts only JSON contract version 1, and turns every failure into a single fail-open message so no other component has to handle cswap errors itself.

## Requirements

### Requirement: Reader invokes only read-only cswap commands

The reader SHALL invoke only `cswap list --json`, `cswap auto --once --dry-run --json` and `cswap config list --json`. The plugin MUST NOT invoke any other cswap command, including `cswap run`, `cswap add`, `cswap remove`, `cswap import`, `cswap threshold`, `cswap disable`, `cswap enable`, `cswap priority`, `cswap config set`, `cswap config unset`, or `cswap auto` without `--dry-run`. The one exception is `cswap switch <number> --json`, which only `AccountSwitcher` SHALL invoke, for `switch-at` and for the switch of a queue. The reader SHALL take the call to run from a closed list of these three, so that it can pass no other argument list to cswap, and cswap SHALL be started from two places in the source: the reader and `AccountSwitcher`.

#### Scenario: Source contains no state-changing invocation

- **WHEN** the plugin source is searched for cswap invocations
- **THEN** every invocation is `cswap list --json`, `cswap auto --once --dry-run --json` or `cswap config list --json`, except one `cswap switch` in `AccountSwitcher`

##### Example: argument lists the source guard accepts and rejects

| Argument list in a source file other than `AccountSwitcher.swift` | Guard |
| --- | --- |
| `["config", "list", "--json"]` | accepted |
| `["config", "set", "autoswitch.threshold", "80"]` | rejected |
| `["config", "unset", "autoswitch.threshold"]` | rejected |
| `["config"]` | rejected |
| `["switch", "2"]` | rejected |
| `["threshold", "2", "80"]` | rejected |
| `["disable", "2"]` | rejected |
| `["auto", "--once", "--json"]` | rejected |
| `["switch" /* target follows */, "2"]` | rejected |

#### Scenario: Switch invocation in another file

- **WHEN** any other source file builds a `cswap switch` argument list
- **THEN** the source-scanning test fails


<!-- @trace
source: idd-3-fix1
updated: 2026-12-21
code:
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Settings.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SettingsTests.swift
  - Tests/CswapCoreTests/SkillTests.swift
-->

---
### Requirement: Reader accepts only schemaVersion 1

The reader SHALL decode cswap's stdout as one JSON object and SHALL accept it only when its `schemaVersion` field equals 1. Any other value, or a missing field, MUST produce the failure `unsupported cswap JSON schemaVersion <value>; update cswap-connector`, where `<value>` is the received value or `missing`.

#### Scenario: Version mismatch is reported, not decoded

- **WHEN** cswap prints a JSON object with `schemaVersion` 2
- **THEN** the reader returns the failure `unsupported cswap JSON schemaVersion 2; update cswap-connector` and decodes no accounts

##### Example: rejected schema versions

| cswap output | Failure |
| --- | --- |
| `{"schemaVersion":2,"accounts":[]}` | `unsupported cswap JSON schemaVersion 2; update cswap-connector` |
| `{"accounts":[]}` | `unsupported cswap JSON schemaVersion missing; update cswap-connector` |


<!-- @trace
source: idd-3-examples-for-existing-tests
updated: 2026-12-21
code:
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/RateLimitTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SessionContextTests.swift
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: Reader fails open with one message per failure

The reader SHALL map each failure to exactly one message and SHALL NOT raise or exit non-zero on behalf of a hook. The messages are fixed per condition. A message SHALL be one line: text that comes from cswap SHALL follow "Texts from cswap are one line".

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
| the same for a read in the background within 30 seconds | `cswap did not answer within 30 s` |
| platform is not macOS | `unsupported platform` |

##### Example: a line break in cswap's message

- **GIVEN** cswap prints an error payload whose message is `first`, a line break and `second`, and exits 1
- **WHEN** the reader maps the failure
- **THEN** the message is `cswap error: first second`

---
### Requirement: Reader bounds every cswap call by a timeout

The reader SHALL terminate a cswap process that has not exited within 5 seconds, or within 30 seconds for a read that neither a session nor a user waits for, and SHALL report the timeout failure. Such reads are the looks of the queue in the background and those of `switch-at` in a terminal after its first one. The look with which `switch-at --background` registers a switch is not one of them, also when it switches at once, because the user waits for it. It MUST NOT leave the child process running after it returns.

#### Scenario: Slow cswap is terminated

- **WHEN** a cswap call has not exited after 5 seconds
- **THEN** the reader terminates the process and returns `cswap did not answer within 5 s`

##### Example: a child that sleeps for 30 seconds

- **GIVEN** a fake cswap that sleeps for 30 seconds, and a limit shortened to 1 second for the test
- **WHEN** it is run
- **THEN** the call ends with a timeout in under 4 seconds and the child process no longer exists

#### Scenario: A busy Mac

- **WHEN** a look in the background reads cswap
- **THEN** cswap has 30 seconds

##### Example: 30 seconds for a look

- **GIVEN** a cswap that does not answer
- **WHEN** it is read for a hook, and then in the background
- **THEN** the limits are 5 and 30 seconds, and each message names its own

##### Example: The result of a switch

- **GIVEN** a queue that goes on with the account in use at 98%
- **WHEN** a look in the background switches
- **THEN** each of its three reads has 30 seconds

##### Example: Due when it is registered

- **GIVEN** a at 99%
- **WHEN** the user registers a switch from a at 95%, and it is made at once
- **THEN** each read has 5 seconds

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

For `cswap config list --json`, the reader SHALL return the entries whose key starts with `autoswitch.`, in cswap's order, each with its key, its value unchanged, and whether it is set. The value SHALL be accepted as any JSON type, including null. An integer that fits in 64 bits, with or without a sign, SHALL be returned exactly, any other number as a double, and a number outside the range of a double as the text `(unreadable)`; this also holds for the own threshold of an account. Of two keys of an object that are the same text in different Unicode forms, one MAY be lost: no setting of cswap has such keys. An entry with another key SHALL be skipped before its value is read. The reader MUST NOT return the payload's `path`, its `unrecognized` list, or any other key. When the payload has no readable `settings` array, the reader SHALL return the failure `cswap error: output had no settings`. The schema, timeout and failure rules of the other invocations SHALL apply.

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

##### Example: numbers and unreadable values

| Value in the payload | Shown as |
| --- | --- |
| `9007199254740993` | `9007199254740993` |
| `99.9` | `99.9` |
| `1e300` | `1e+300` |
| `1e400` | `(unreadable)` |

##### Example: rows outside autoswitch

- **GIVEN** the entries `{"key":"ui.example","value":1e400}`, `{"key":7}`, `5` and `{"key":"autoswitch.threshold","value":80,"isSet":true}`
- **WHEN** the reader decodes the payload
- **THEN** it returns only `autoswitch.threshold` with the value 80

##### Example: Large integers

- **GIVEN** a setting with the value 18446744073709551615
- **WHEN** the settings are read
- **THEN** the value is the same integer

---
### Requirement: Reader decodes each account's own switch settings

For each account of `cswap list --json`, the reader SHALL return the account's own `threshold`, as cswap printed it, when cswap reports one and no threshold otherwise, and SHALL treat an account as disabled only when cswap reports `disabled` as true. A `threshold` or `disabled` value of an unexpected type MUST NOT fail the account list.

#### Scenario: Accounts with and without settings of their own

- **WHEN** one account row has `threshold`, one has `disabled` true, and one has neither key
- **THEN** the reader returns a threshold only for the first, marks only the second as disabled, and returns the third with neither

##### Example: three accounts

| Account row | Threshold | Disabled |
| --- | --- | --- |
| #1 with `"threshold": 70` | 70 | no |
| #2 with `"disabled": true` | none | yes |
| #3 with neither key | none | no |

##### Example: unexpected types on an account

- **GIVEN** account 1 with `"threshold": "70"` (a string) and account 2 with `"disabled": "yes"`
- **WHEN** the reader decodes the list
- **THEN** both accounts are returned, account 1 has the threshold `70` as text, account 2 is not disabled, and the accounts block still has one line for each

<!-- @trace
source: idd-3-fix1
updated: 2026-12-21
code:
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Settings.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SettingsTests.swift
  - Tests/CswapCoreTests/SkillTests.swift
-->

---
### Requirement: Texts from cswap are one line

In every text that cswap reports, the reader SHALL put one space in place of control characters, line breaks and characters that change the direction of the text. So no alias, name or message can add a line to an output or a prompt. Only the values of cswap's settings SHALL be passed on unchanged; `cswap_settings` keeps each of them on its line.

#### Scenario: Texts with control characters

- **WHEN** an alias or an error message has such characters
- **THEN** one space is there instead

##### Example: A line break in an alias

- **GIVEN** the alias of b has a line break, an escape sequence and a right-to-left mark
- **WHEN** the accounts are read
- **THEN** the alias is one line without them, and everything else is the same
