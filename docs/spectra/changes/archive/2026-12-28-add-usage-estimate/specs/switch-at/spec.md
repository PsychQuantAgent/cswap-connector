## ADDED Requirements

### Requirement: The status shows the estimate

While a registered switch or plan runs, `--status` SHALL show the estimate for the account in use, from the percentages the watcher recorded. It SHALL NOT call cswap for it.

#### Scenario: Nothing is registered

- **WHEN** `--status` runs and nothing is registered
- **THEN** no estimate is shown
