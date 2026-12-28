## MODIFIED Requirements

### Requirement: Only one can be registered

`--background` SHALL exit 9 with one line that shows the existing registration, a single switch or a plan, when one has not ended. It SHALL replace one that has ended. When several run at the same time, one SHALL register and the others SHALL report it.

#### Scenario: Second registration

- **WHEN** one is registered and `--background` runs again
- **THEN** it exits 9, and the existing one keeps running unchanged

#### Scenario: Plan and single switch

- **WHEN** a plan is registered and a single switch is to be registered, or the other way round
- **THEN** the second is refused

### Requirement: A failed switch is tried again

When the account list does not show `--to` as active after `cswap switch` ran, `switch-at` SHALL log the failure and decide again at every later read, with the same checks as before the first attempt. It SHALL NOT run `cswap switch` again before a wait has passed: 1 minute after the first failure, then 2, 5, and 10 minutes after each later one. When that read shows `--to` as active, it SHALL exit 0 without switching again. When `--until` passes after one or more failed attempts, also during a read, it SHALL exit 6.

#### Scenario: Failure followed by a success

- **WHEN** the first `cswap switch` fails and `--from` is still active and above the threshold at the first read after the wait
- **THEN** `cswap switch` runs a second time, and `switch-at` exits 0 when `--to` is active

#### Scenario: Attempt that worked after all

- **WHEN** `cswap switch` timed out and the next read shows `--to` as active
- **THEN** `switch-at` exits 0 and does not run `cswap switch` again

#### Scenario: Switch that keeps failing

- **WHEN** every attempt fails and `--interval` is 60 seconds
- **THEN** the waits before the next attempts are 1, 2, 5, 10 and 10 minutes

## ADDED Requirements

### Requirement: The end is reported at the next session start

When a registered switch or plan has ended, also with `--cancel`, it SHALL leave one report: each switch with its time and the usage read then, the skipped accounts, each account that was never used with the reason it could not be taken at the last reading, and why it ended. The report SHALL start with `cswap switch report:` and not with `cswap-connector:`. A new registration SHALL keep a report that has not been shown.

#### Scenario: Cancelled after it ended by itself

- **WHEN** a run has ended by itself and `--cancel` runs before its LaunchAgent is gone
- **THEN** the report of the run is kept and no second one is written
