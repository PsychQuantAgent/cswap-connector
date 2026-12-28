## ADDED Requirements

### Requirement: cswap_usage shows the estimate

The accounts block of `cswap_usage` SHALL contain the same line as the block at session start. The JSON of the accounts SHALL stay as cswap returned it.

#### Scenario: Mid-session

- **WHEN** Claude calls `cswap_usage`
- **THEN** the new use in the logs is read first, for at most five seconds
