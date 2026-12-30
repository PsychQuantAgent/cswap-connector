## ADDED Requirements

### Requirement: At 100 the limit itself is the threshold

For a single switch, `--at` SHALL accept a percentage from 40 to 99.9, or 100, and nothing else. With `--at 100`, `--from` SHALL count as having reached the threshold only when it meets "100% means that the limit was reached" of `switch-plan`. Errors SHALL count from the registration on, also after a restart, or without `--background` from the start of the command. While only the error is missing, the log SHALL say what `--from` shows and that no request stopped by its limit was found, and `--status` SHALL show that line. The dry run SHALL NOT read the logs. The end time, the retries, the single success and the end after a manual switch SHALL be as for every other `--at`.

#### Scenario: Shown but not reached

- **WHEN** `--at` is 100, `--from` shows 100, and no request was stopped by its limit before `--until`
- **THEN** `switch-at` never runs `cswap switch` and exits 5

#### Scenario: Reached

- **WHEN** `--at` is 100, `--from` shows 99 or 100, and its limit stops a request
- **THEN** `cswap switch` runs once for `--to` at the next reading

#### Scenario: Between 99.9 and 100

- **WHEN** `--at` is 99.95
- **THEN** `switch-at` exits 2

### Requirement: An account at 99 is never switched to

`switch-at` SHALL treat `--to` as full from `--at` on, and at the latest from 99.

#### Scenario: Target at 99

- **WHEN** `--at` is 100, `--from` has reached its limit, and `--to` is at 99
- **THEN** `switch-at` exits 3 without switching
