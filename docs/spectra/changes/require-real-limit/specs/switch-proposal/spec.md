## ADDED Requirements

### Requirement: The skill explains 100% as the limit

The `cswap-switch` skill SHALL tell Claude that 100% in a plan means that the limit was reached, not the percentage that is shown. When an account can be left at 100, Claude SHALL say before the user agrees that at least one request fails before the switch and that the user has to continue that session.

#### Scenario: The user chooses to use everything up

- **WHEN** Claude shows the last version of a plan with `use-everything-up`
- **THEN** it says that a request fails before each switch at 100%
