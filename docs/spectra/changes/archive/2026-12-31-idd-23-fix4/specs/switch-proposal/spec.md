## MODIFIED Requirements

### Requirement: The next prompt delivers the proposal once

The plugin SHALL register a UserPromptSubmit command hook that reads `pending/<session_id>.json` for the current session. A prompt that is recognised as one of someone else SHALL leave the file where it is; which ones are recognised is in "Claude learns of the question with the next prompt" of `account-queue`. The prompt with which Claude Code goes on after a reset SHALL delete the file without output, because the limit is over then. With any other prompt, when the file exists and is at most 30 minutes old, the hook SHALL print the proposal, with both commands, the sentence `Switching happens only after the user agrees.`, and that only the user's own words count, as context, and SHALL delete the file. A file older than 30 minutes SHALL be deleted without output. The hook SHALL NOT invoke cswap.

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

#### Scenario: A prompt of someone else comes first

- **WHEN** a message of another session, an agent or a teammate, or a task notification is the next prompt
- **THEN** the proposal waits for the user's prompt

##### Example: Left for the user

- **GIVEN** a proposal of the queue, and one of cswap
- **WHEN** a message of an agent comes, and then the user writes
- **THEN** only the user's prompt gets the proposal, which says whose words count

##### Example: The limit is over

- **GIVEN** a proposal of the queue
- **WHEN** Claude Code goes on by itself after the reset, and then the user writes
- **THEN** neither prompt gets the proposal, and the file is deleted
