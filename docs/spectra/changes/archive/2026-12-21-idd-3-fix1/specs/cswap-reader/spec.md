## MODIFIED Requirements

### Requirement: Reader invokes only read-only cswap commands

The reader SHALL invoke only `cswap list --json`, `cswap auto --once --dry-run --json` and `cswap config list --json`. The plugin MUST NOT invoke any other cswap command, including `cswap switch`, `cswap run`, `cswap add`, `cswap remove`, `cswap import`, `cswap threshold`, `cswap disable`, `cswap enable`, `cswap priority`, `cswap config set`, `cswap config unset`, or `cswap auto` without `--dry-run`. The reader SHALL take the call to run from a closed list of these three, so that no other argument list can be passed to cswap, and cswap SHALL be started from one place in the source.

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
| `["auto", "--once", "--json"]` | rejected |
| `["switch" /* target follows */, "2"]` | rejected |

### Requirement: Reader fails open with one message per failure

The reader SHALL map each failure to exactly one message and SHALL NOT raise or exit non-zero on behalf of a hook. The messages are fixed per condition. A message SHALL be one line: control characters and line separators in text that comes from cswap SHALL be written as `\uXXXX`.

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

##### Example: a line break in cswap's message

- **GIVEN** cswap prints an error payload whose message is `first`, a line break and `second`, and exits 1
- **WHEN** the reader maps the failure
- **THEN** the message is `cswap error: first\u000asecond`

### Requirement: Reader decodes the switch settings

For `cswap config list --json`, the reader SHALL return the entries whose key starts with `autoswitch.`, in cswap's order, each with its key, its value unchanged, and whether it is set. The value SHALL be accepted as any JSON type, including null. An integer that fits in 64 bits SHALL be returned exactly, any other number as a double, and a number outside the range of a double as the text `(unreadable)`. An entry with another key SHALL be skipped before its value is read. The reader MUST NOT return the payload's `path`, its `unrecognized` list, or any other key. When the payload has no readable `settings` array, the reader SHALL return the failure `cswap error: output had no settings`. The schema, timeout and failure rules of the other invocations SHALL apply.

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
