## ADDED Requirements

### Requirement: The skill drafts a plan and asks once

The `cswap-switch` skill SHALL tell Claude to draft a plan with the active account first and the others by weekly reset, soonest first, to check it with `--dry-run`, and to show it as a table with the account, its usage now, its reset time and its leave condition, together with the deadline. It SHALL state that the plan switches the login of every Claude Code session on the Mac and that per-model limits are not counted. Claude SHALL register the plan only after the user confirms it, and any later change needs a new confirmation. For a single switch, the skill SHALL still forbid Claude to rank accounts.

#### Scenario: The user edits the draft

- **WHEN** the user changes the order after the table was shown
- **THEN** Claude shows the new table and asks again before it registers the plan
