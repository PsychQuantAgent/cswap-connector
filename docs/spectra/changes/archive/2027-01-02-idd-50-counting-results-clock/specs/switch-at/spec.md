## MODIFIED Requirements

### Requirement: At 100 the limit itself is the threshold

For a single switch, `--at` SHALL accept a percentage from 40 to 99.9, or 100, and nothing else. With `--at 100`, `--from` SHALL count as having reached the threshold only when it shows at least 99% and Claude Code logged the error of a request that this limit stopped. Errors SHALL count from the registration on, also after a restart, or without `--background` from the start of the command, before its first read. When a look finds that the clock of the Mac was set back, an error that is logged after that SHALL count as well. When the clock went back by less than the time since the look before, no look can find that, and an error can be missed. Errors from up to 10 minutes before the look that notices it, and those of a clock that was ahead, can count too, also ones of the account before; they still have to name the reset of the window in use. An error of the 5-hour limit SHALL count only when the 5-hour window is a reason, and one of the weekly limit only for the 7-day window. The logs do not say which account an error belongs to. So an error of another account, from a session of `cswap run`, SHALL count when it names the same window and the same reset as that of `--from`, which then shows at least 99% itself: the switch comes a little early, and nothing better is known. While only the error is missing, a run in a terminal SHALL say what `--from` shows and that no request stopped by its limit was found. The dry run SHALL NOT read the logs. The end time, the retries, the single success and the end after a manual switch SHALL be as for every other `--at`.

#### Scenario: Shown but not reached

- **WHEN** `--at` is 100, `--from` shows 100, and no request was stopped by its limit before `--until`
- **THEN** `switch-at` never runs `cswap switch` and exits 5

#### Scenario: Reached

- **WHEN** `--at` is 100, `--from` shows 99 or 100, and its limit stops a request
- **THEN** `cswap switch` runs once for `--to` at the next reading

##### Example: The error, not the percentage

- **GIVEN** `--at 100`, and a at 100% for several reads
- **WHEN** Claude Code logs that the limit of a stopped a request
- **THEN** the next read switches once to b, and none before it did

##### Example: A request that fails during the first read

- **GIVEN** `--at 100`, and a at 100%
- **WHEN** the limit of a stops a request while the first read is running
- **THEN** the next read switches to b

#### Scenario: Between 99.9 and 100

- **WHEN** `--at` is 99.95
- **THEN** `switch-at` exits 2

#### Scenario: The error of another window

- **WHEN** the 5-hour limit stopped a request, and that window resets within 1 hour
- **THEN** the 7-day window does not count as used up

##### Example: The 5-hour limit

- **GIVEN** a at 100% of its 5 hours, which reset in 30 minutes, and at 99% of its week
- **WHEN** the logs have an error of the 5-hour limit, and in another case one of the weekly limit
- **THEN** only in the second case the limit was reached

#### Scenario: The clock goes back while the limit is waited for

- **WHEN** the clock of the Mac is set back to before the start, and then the limit stops a request
- **THEN** the next read switches

##### Example: A registered switch after the clock went back

- **GIVEN** a registered switch at 100, a at 100%, and a clock that goes back to 20 seconds or 30 minutes before the registration
- **WHEN** the limit of a stops a request, before or after the next look
- **THEN** a look switches to b

##### Example: In a terminal after the clock went back

- **GIVEN** the same in a terminal, and a clock that goes back by 30 seconds, 90 seconds or 30 minutes
- **WHEN** the limit of a stops a request at once or some reads later
- **THEN** `cswap switch` runs once for b
