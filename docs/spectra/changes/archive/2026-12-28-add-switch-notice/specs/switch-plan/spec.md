## MODIFIED Requirements

### Requirement: The status tells a shown 100% from a reached one

While only a limit error is missing before the account in use is left, `--status` and the log SHALL say what the account shows and that no request stopped by its limit was found. The dry run SHALL say what 100% means, and when an account can be left at 100, that at least one request fails before the switch and that the session it stops is told to go on a few minutes after the switch.

#### Scenario: Status at a shown 100%

- **WHEN** the account in use shows 100, no request was stopped, and the user runs `--status`
- **THEN** its line says that it shows 100% but no request stopped by its limit was found yet
