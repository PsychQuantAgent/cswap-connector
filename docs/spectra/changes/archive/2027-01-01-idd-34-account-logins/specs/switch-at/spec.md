## MODIFIED Requirements

### Requirement: An unknown target is waited for

When `--from` has reached `--at` and the usage of `--to` is unknown or outdated, `switch-at` SHALL log once that it is waiting, and why when the target needs a login (capability `account-login`), and SHALL keep polling. With `--background`, each look SHALL use the same rule. It SHALL NOT switch until the usage of `--to` is known and below `--at`.

#### Scenario: Target becomes readable

- **WHEN** `--from` is at 99, the usage of `--to` is unknown in two polls, and the third shows it at 5
- **THEN** `switch-at` logs the wait once and switches on the third poll

##### Example: In the background too

- **GIVEN** a at 96%, and b with a 5-hour window whose reset has passed
- **WHEN** `switch-at --from a --to b --at 95 --background` runs, and cswap reports b as it is now 2 minutes later
- **THEN** nothing is switched at first, and the next look switches to b
