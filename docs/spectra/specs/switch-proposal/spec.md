# switch-proposal Specification

## Purpose

cswap-connector helps the user decide whether to move to another cswap account, without ever moving them. It teaches Claude a propose-only rule through the `cswap-switch` skill and, after a rate-limit failure, passes cswap's own proposed account to Claude and to the user.

## Requirements

### Requirement: Claude proposes switches and never runs them unasked

The `cswap-switch` skill SHALL instruct Claude to propose a switch by showing `cswap switch <email>` (all sessions) or `cswap run <email>` (this terminal only), to run the command only after the user agrees in the conversation, to apply the same rule to every command that changes a cswap setting, to use the two read-only cswap commands behind `cswap_settings` when an older binary does not have that tool, and to state that on macOS a running session picks the switch up after Claude Code's Keychain cache expires, about 30 seconds.

#### Scenario: Skill content states the rule

- **WHEN** the installed `skills/cswap-switch/SKILL.md` is read
- **THEN** it contains both commands, the requirement to wait for the user's agreement, the same requirement for commands that change a setting, the two read-only commands, and the Keychain-cache note

##### Example: the shipped skill file

- **GIVEN** the file `plugins/cswap-connector/skills/cswap-switch/SKILL.md`
- **WHEN** its sections are read
- **THEN** "How to propose" has `cswap switch <email>`, `cswap run <email>` and "only after the user agrees", "Questions about the settings" has "only after the user agrees" and the two read-only commands `cswap config list --json` and `cswap list --json`, and "After a switch" has "about 30 seconds"


<!-- @trace
source: idd-3-fix1
updated: 2026-12-21
code:
  - Sources/CswapCore/Models.swift
  - Sources/CswapCore/Reader.swift
  - Sources/CswapCore/Settings.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SettingsTests.swift
  - Tests/CswapCoreTests/SkillTests.swift
-->

---
### Requirement: Rate-limit failure records cswap's proposal

The plugin SHALL register a StopFailure command hook with matcher `rate_limit`. The hook SHALL run the reader's dry-run tick. On a `switch` outcome it SHALL write `pending/<session_id>.json` under the plugin data directory, holding the proposed account, the trigger and the creation time, and, when `notified/<session_id>` does not exist under the plugin data directory, SHALL create it and return a `terminalSequence` containing an OSC 9 notification that names the proposed account. A later `switch` outcome in the same session SHALL write the pending file and SHALL NOT return a notification. On `no-switch`, `blocked` or any reader failure it SHALL write nothing and return nothing.

#### Scenario: Burst throttling on an account with quota

- **WHEN** a turn ends with `error` `rate_limit` and the dry-run outcome is `no-switch`
- **THEN** no pending file is written and no notification is emitted

#### Scenario: Active account at its limit

- **WHEN** a turn ends with `error` `rate_limit` and the dry-run outcome is `switch` to account 2 `b@example.com`
- **THEN** `pending/<session_id>.json` names account 2 and the hook returns a `terminalSequence` OSC 9 notification naming `b@example.com`

#### Scenario: Second proposal in the same session

- **WHEN** a second `rate_limit` failure in the same session again yields a `switch` outcome
- **THEN** the pending file is rewritten with the new proposal and the hook returns no `terminalSequence`

##### Example: first and second switch in one session

- **GIVEN** a dry-run outcome `switch` to account 2 `b@example.com`, trigger `at-limit`
- **WHEN** two `rate_limit` failures happen in session `s1`
- **THEN** each writes `pending/s1.json` naming account 2, the first returns an OSC 9 `terminalSequence` that contains `b@example.com`, and the second returns nothing


<!-- @trace
source: idd-3-examples-for-existing-tests
updated: 2026-12-21
code:
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/RateLimitTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SessionContextTests.swift
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->

---
### Requirement: The next prompt delivers the proposal once

The plugin SHALL register a UserPromptSubmit command hook that reads `pending/<session_id>.json` for the current session. When the file exists and is at most 30 minutes old, the hook SHALL print the proposal, with both commands and the sentence `Switching happens only after the user agrees.`, as context, and SHALL delete the file. A file older than 30 minutes SHALL be deleted without output. The hook SHALL NOT invoke cswap.

#### Scenario: Proposal delivered and consumed

- **WHEN** the user sends a prompt and a 2-minute-old pending file exists for the session
- **THEN** Claude's context for that prompt contains the proposal, and the file no longer exists

#### Scenario: Expired proposal discarded

- **WHEN** the user sends a prompt and the pending file is 45 minutes old
- **THEN** nothing is added to context and the file is deleted

##### Example: a fresh and an expired proposal

| Age of the pending file | Output | File afterwards |
| --- | --- | --- |
| 2 minutes | the proposal for account 2 with both commands | deleted |
| 45 minutes | nothing | deleted |

<!-- @trace
source: idd-3-examples-for-existing-tests
updated: 2026-12-21
code:
  - Tests/CswapCoreTests/MCPTests.swift
  - Tests/CswapCoreTests/RateLimitTests.swift
  - Tests/CswapCoreTests/ReaderTests.swift
  - Tests/CswapCoreTests/SessionContextTests.swift
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
-->