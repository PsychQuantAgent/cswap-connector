## MODIFIED Requirements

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
