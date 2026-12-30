## MODIFIED Requirements

### Requirement: Claude proposes switches and never runs them unasked

The `cswap-switch` skill SHALL instruct Claude to propose a switch by showing `cswap switch <email>` (all sessions) or `cswap run <email>` (this terminal only), to run the command only after the user agrees in the conversation, to apply the same rule to every command that changes a cswap setting, to use the two read-only cswap commands behind `cswap_settings` when an older binary does not have that tool, and to state that on macOS a running session picks the switch up after Claude Code's Keychain cache expires, about 30 seconds. The skill SHALL describe `switch-at` as the only way to agree to a switch in advance.

#### Scenario: Skill content states the rule

- **WHEN** the installed `skills/cswap-switch/SKILL.md` is read
- **THEN** it contains both commands, the requirement to wait for the user's agreement, the same requirement for commands that change a setting, the two read-only commands, the Keychain-cache note, and the conditions for `switch-at`

##### Example: the shipped skill file

- **GIVEN** the file `plugins/cswap-connector/skills/cswap-switch/SKILL.md`
- **WHEN** its sections are read
- **THEN** "How to propose" has `cswap switch <email>`, `cswap run <email>` and "only after the user agrees", "Questions about the settings" has "only after the user agrees" and the two read-only commands `cswap config list --json` and `cswap list --json`, and "After a switch" has "about 30 seconds"
