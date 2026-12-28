## ADDED Requirements

### Requirement: SessionStart hands over reports of ended runs

After the accounts block, or after the line that replaces it when cswap cannot be read, the SessionStart hook SHALL add each report of an ended switch or plan and ask Claude to tell the user. Each report SHALL be shown at one session start only.

#### Scenario: Two sessions start

- **WHEN** a plan has ended and two sessions start
- **THEN** one of them gets the report
