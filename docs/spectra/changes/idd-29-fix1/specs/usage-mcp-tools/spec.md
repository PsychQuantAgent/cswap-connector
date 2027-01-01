## MODIFIED Requirements

### Requirement: cswap_switch_preview reports cswap's own choice

`cswap_switch_preview` SHALL return the reader's dry-run outcome, except for the account of a `switch` result with a small plan, for which the capability `switch-proposal` decides. For that it SHALL read the accounts too; a failure of that read SHALL NOT be a failure of the tool. Both reads together SHALL take no more than the time that the hook after a rate limit has for its reads. A `switch` result SHALL name the account with its number and email address, and SHALL end with the commands `cswap switch <number>` and `cswap run <number>`, and with the sentence `Switching happens only after the user agrees.` The number is used because two accounts can have the same email address.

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

##### Example: A slow cswap

- **GIVEN** a cswap that needs 1.3 seconds for the dry run
- **WHEN** `cswap_switch_preview` is called
- **THEN** the read of the accounts gets only the rest of the 6 seconds

---
### Requirement: Tool failures are reported as tool errors

On a reader failure, `cswap_usage`, `cswap_switch_preview` and `cswap_settings` SHALL each return a result with `isError` true whose text is `cswap-connector: <reader message>`, and the server SHALL keep running. When a tool needs more than one cswap call and one of them fails, other than the read of the accounts in `cswap_switch_preview`, the result SHALL hold only that failure and no data from another call, and no further call SHALL be made after a failed one.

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
| `{"schemaVersion":1,"error":{"message":"bad settings file"}}`, exit 1 | not called | `cswap-connector: cswap error: bad settings file` |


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
