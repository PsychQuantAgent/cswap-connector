## ADDED Requirements

### Requirement: SessionStart hands over a question

When a question about the running plan is stored, the SessionStart hook SHALL add it after the accounts block and the reports, with the instruction to ask the user and to change nothing without the user's agreement. The question SHALL be shown once.

#### Scenario: Two sessions start

- **WHEN** a question is stored and two sessions start
- **THEN** one of them gets it
