## MODIFIED Requirements

### Requirement: cswap_settings reports the switch settings as cswap reports them

`cswap_settings` SHALL return two text content items. The first SHALL start with the line `cswap switch settings`, followed by one line per `autoswitch.*` setting with its value (`none` for null) and `(set)` or `(default)`, then the line `accounts`, then one line per account that shows its own threshold and `disabled`, each only when it applies, or `no settings of its own` when neither does, and SHALL end with the line `cswap does not report whether auto-switch is running.` The second SHALL be a JSON object with `settings` (`key`, `value`, `isSet`) and `accounts` (`number`, `email`, `active`, `threshold`, `disabled`), with `threshold` null for an account without one. The tool MUST NOT state which switch line applies to an account, and a successful result MUST NOT hold the `path` field of the settings. Every setting and every account SHALL take exactly one line of the first item: control characters and line separators in a setting SHALL be written there as `\uXXXX`, one above U+FFFF as two of these, and one inside of a list or an object as JSON writes it, for example `\n`, while the second item keeps the original value. The list of accounts has none any more ("Texts from cswap are one line" in `cswap-reader`).

#### Scenario: Settings and account policies are listed

- **WHEN** Claude calls `cswap_settings` and both cswap calls succeed
- **THEN** the first item lists every `autoswitch.*` setting and every account, and the second item parses as a JSON object with the same settings and accounts

##### Example: one threshold set, one account with its own line, one disabled

- **GIVEN** `autoswitch.threshold` = 80.0 (set), `autoswitch.weeklyThreshold` = null (default), account 1 `a@example.com` with its own threshold 70, account 2 `b@example.com` disabled, account 3 `c@example.com` active with neither
- **WHEN** Claude calls `cswap_settings`
- **THEN** the first item contains the lines `autoswitch.threshold: 80 (set)`, `autoswitch.weeklyThreshold: none (default)`, `- 1 a@example.com · own threshold 70`, `- 2 b@example.com · disabled` and `* 3 c@example.com (active) · no settings of its own`, and neither item contains the settings file's path

##### Example: a line break in a setting

- **GIVEN** `autoswitch.model` is set to the text `Fable`, a line break and `Sonnet`
- **WHEN** the two items are rendered
- **THEN** the first item has the single line `autoswitch.model: Fable\u000aSonnet (set)`, and the second item holds the original text

##### Example: Values in a list and large values

- **GIVEN** settings with a list that holds a line break, with a control character above U+FFFF, and with 18446744073709551615
- **WHEN** the first item is rendered
- **THEN** each has one line, the characters are visible as `\n` and `\udb40\udc01`, and the integer is exact
