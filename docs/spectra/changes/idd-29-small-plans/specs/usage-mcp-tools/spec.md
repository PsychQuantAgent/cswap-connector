## MODIFIED Requirements

### Requirement: cswap_switch_preview reports cswap's own choice

`cswap_switch_preview` SHALL return the reader's dry-run outcome, except for the account of a `switch` result with a small plan, for which the capability `switch-proposal` decides. For that it SHALL read the accounts too; a failure of that read SHALL NOT be a failure of the tool. A `switch` result SHALL name the account with its number and email address, and SHALL end with the commands `cswap switch <number>` and `cswap run <number>`, and with the sentence `Switching happens only after the user agrees.` The number is used because two accounts can have the same email address.

#### Scenario: Preview proposes without switching

- **WHEN** the dry-run outcome is `switch` to account 2 `b@example.com`
- **THEN** the tool result names account 2, contains `cswap switch 2` and `cswap run 2`, and the active account in `cswap list --json` is unchanged afterwards

##### Example: The commands have the number

- **GIVEN** a cswap that would switch to account 2 `b@example.com`
- **WHEN** `cswap_switch_preview` is called
- **THEN** the text starts with `switch`, has `account 2 (b@example.com)`, `cswap switch 2` and `cswap run 2`, and ends with `Switching happens only after the user agrees.`

##### Example: The accounts cannot be read

- **GIVEN** a cswap that would switch to account 2, and that fails to list the accounts
- **WHEN** `cswap_switch_preview` is called
- **THEN** the result is no error and names account 2
