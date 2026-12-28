## MODIFIED Requirements

### Requirement: Claude proposes switches and never runs them unasked

The `cswap-switch` skill SHALL instruct Claude to propose a switch by showing `cswap switch <email>` (all sessions) or `cswap run <email>` (this terminal only), to run the command only after the user agrees in the conversation, and to state that on macOS a running session picks the switch up after Claude Code's Keychain cache expires, about 30 seconds. The skill SHALL describe `switch-at` as the only way to agree to a switch in advance.

#### Scenario: Skill content states the rule

- **WHEN** the installed `skills/cswap-switch/SKILL.md` is read
- **THEN** it contains both commands, the requirement to wait for the user's agreement, the Keychain-cache note, and the conditions for `switch-at`
