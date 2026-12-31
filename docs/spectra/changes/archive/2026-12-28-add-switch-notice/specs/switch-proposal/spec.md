## MODIFIED Requirements

### Requirement: The skill explains 100% as the limit

The `cswap-switch` skill SHALL tell Claude that 100% in a plan means that the limit was reached, not the percentage that is shown. Claude SHALL turn "until it is used up" and "at 100%" into `--at 100` for a single switch. When an account can be left at 100, Claude SHALL say before the user agrees, also to a single switch, that at least one request fails before the switch and that the session it stops is told to go on 2 to 7 minutes after it.

#### Scenario: The user chooses to use everything up

- **WHEN** Claude shows the last version of a plan with `use-everything-up`
- **THEN** it says that a request fails before each switch at 100%, and none before a switch at the reset
