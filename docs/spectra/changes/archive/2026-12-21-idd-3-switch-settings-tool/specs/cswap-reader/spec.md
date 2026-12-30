## MODIFIED Requirements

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

## ADDED Requirements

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
