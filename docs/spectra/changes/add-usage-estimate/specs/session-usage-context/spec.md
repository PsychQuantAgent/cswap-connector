## ADDED Requirements

### Requirement: The block shows the estimate

The accounts block SHALL have a line below the active account that starts with `estimate:`, when the usage of that account could be read. Every failure of the estimate SHALL only leave the line out.

#### Scenario: The active account cannot be read

- **WHEN** cswap has no usage for the active account
- **THEN** no estimate is shown, also not one of the account that was active before
