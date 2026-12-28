## MODIFIED Requirements

### Requirement: Only one can be registered

`--background` SHALL exit 9 with one line that shows the existing registration, a single switch or a plan, when one has not ended. It SHALL replace one that has ended. When several run at the same time, one SHALL register and the others SHALL report it.

#### Scenario: Second registration

- **WHEN** one is registered and `--background` runs again
- **THEN** it exits 9, and the existing one keeps running unchanged

#### Scenario: Plan and single switch

- **WHEN** a plan is registered and a single switch is to be registered, or the other way round
- **THEN** the second is refused

## ADDED Requirements

### Requirement: The end is reported at the next session start

When a registered switch or plan has ended, also with `--cancel`, it SHALL leave one report: each switch with its time and the usage read then, the skipped accounts, each account that was never used with the reason it could not be taken at the last reading, and why it ended. The report SHALL start with `cswap switch report:` and not with `cswap-connector:`. A new registration SHALL keep a report that has not been shown.

#### Scenario: Cancelled after it ended by itself

- **WHEN** a run has ended by itself and `--cancel` runs before its LaunchAgent is gone
- **THEN** the report of the run is kept and no second one is written
