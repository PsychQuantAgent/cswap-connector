## MODIFIED Requirements

### Requirement: cswap_usage returns the accounts block and decoded data

`cswap_usage` SHALL return two text content items: first the same `cswap accounts` block that SessionStart injects, then a JSON array with one object per account holding `number`, `email`, `active`, `plan` and its windows.

#### Scenario: Usage tool on a working cswap

- **WHEN** Claude calls `cswap_usage` and `cswap list --json` succeeds
- **THEN** the first content item starts with `cswap accounts` and the second parses as a JSON array whose length equals the number of accounts

##### Example: three accounts through cswap_usage

- **GIVEN** `cswap list --json` returns three accounts
- **WHEN** Claude calls `cswap_usage`
- **THEN** the result has two text items: the first starts with `cswap accounts`, the second is a JSON array of 3 objects

### Requirement: cswap_switch_preview reports cswap's own choice

`cswap_switch_preview` SHALL return the reader's dry-run outcome. A `switch` result SHALL end with the commands `cswap switch <email>` and `cswap run <email>`, and with the sentence `Switching happens only after the user agrees.`

#### Scenario: Preview proposes without switching

- **WHEN** the dry-run outcome is `switch` to account 2 `b@example.com`
- **THEN** the tool result names account 2, contains `cswap switch b@example.com` and `cswap run b@example.com`, and the active account in `cswap list --json` is unchanged afterwards

##### Example: a proposed switch to account 2

- **GIVEN** the dry-run outcome is `switch` to account 2 `b@example.com`
- **WHEN** Claude calls `cswap_switch_preview`
- **THEN** the text starts with `switch`, contains `cswap switch b@example.com` and `cswap run b@example.com`, and ends with `Switching happens only after the user agrees.`
