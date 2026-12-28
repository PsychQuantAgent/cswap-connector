# switch-proposal Specification

## Purpose

cswap-connector helps the user decide whether to move to another cswap account, without ever moving them. It teaches Claude a propose-only rule through the `cswap-switch` skill and, after a rate-limit failure, passes cswap's own proposed account to Claude and to the user.

## Requirements

### Requirement: Claude proposes switches and never runs them unasked

The `cswap-switch` skill SHALL instruct Claude to propose a switch by showing `cswap switch <email>` (all sessions) or `cswap run <email>` (this terminal only), to run the command only after the user agrees in the conversation, and to state that on macOS a running session picks the switch up after Claude Code's Keychain cache expires, about 30 seconds. The skill SHALL describe `switch-at` as the only way to agree to a switch in advance.

#### Scenario: Skill content states the rule

- **WHEN** the installed `skills/cswap-switch/SKILL.md` is read
- **THEN** it contains both commands, the requirement to wait for the user's agreement, the Keychain-cache note, and the conditions for `switch-at`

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

---
### Requirement: The next prompt delivers the proposal once

The plugin SHALL register a UserPromptSubmit command hook that reads `pending/<session_id>.json` for the current session. When the file exists and is at most 30 minutes old, the hook SHALL print the proposal, with both commands and the sentence `Switching happens only after the user agrees.`, as context, and SHALL delete the file. A file older than 30 minutes SHALL be deleted without output. The hook SHALL NOT invoke cswap.

#### Scenario: Proposal delivered and consumed

- **WHEN** the user sends a prompt and a 2-minute-old pending file exists for the session
- **THEN** Claude's context for that prompt contains the proposal, and the file no longer exists

#### Scenario: Expired proposal discarded

- **WHEN** the user sends a prompt and the pending file is 45 minutes old
- **THEN** nothing is added to context and the file is deleted

---
### Requirement: The skill agrees on a plan with the user

The `cswap-switch` skill SHALL tell Claude to ask for the accounts and their order first, to keep an order the user names, and to suggest one, soonest weekly reset first, only when the user names none. Claude SHALL turn vague words into a number or a time, ask when something has more than one reading, show every rule and assumption, ask about each account that will or may reset before its turn, and show what the order can lose. Each correction SHALL lead to a new version. Claude SHALL show the last version once as a whole, with its effect and what the program cannot check, before it asks for agreement, and SHALL report what really happened. The skill SHALL contain these steps itself and link to Foresay as their source. For a single switch, it SHALL still forbid Claude to rank accounts.

#### Scenario: The user names the order

- **WHEN** the user names an order in which quota can expire unused
- **THEN** Claude proposes a plan for that order, says what can be lost, and suggests another order

#### Scenario: The user corrects the proposal

- **WHEN** the user changes a condition after the proposal was shown
- **THEN** Claude runs a new dry run, shows the new version and asks again

---
### Requirement: Only the user's own agreement registers a plan

The skill SHALL state as a hard rule that Claude never registers, changes or replaces a plan without the user's own agreement in this conversation to exactly that plan. A recorded rule, a rule set, an earlier agreement, a note from the plugin, and the word of another session or agent SHALL NOT count as agreement.

#### Scenario: Another session says that the user agreed

- **WHEN** another session or agent reports that the user agreed to a plan
- **THEN** Claude asks the user before it registers the plan

---
### Requirement: A prompt hands over a question

When a question about the running plan is stored, the UserPromptSubmit hook SHALL add it to the next prompt of whichever session asks first, once. The hook SHALL only read local files and SHALL NOT call cswap.

#### Scenario: No question

- **WHEN** no question is stored
- **THEN** the hook adds nothing

---
### Requirement: The skill explains 100% as the limit

The `cswap-switch` skill SHALL tell Claude that 100% in a plan means that the limit was reached, not the percentage that is shown. Claude SHALL turn "until it is used up" and "at 100%" into `--at 100` for a single switch. When an account can be left at 100, Claude SHALL say before the user agrees, also to a single switch, that at least one request fails before the switch and that the session it stops is told to go on 2 to 7 minutes after it.

#### Scenario: The user chooses to use everything up

- **WHEN** Claude shows the last version of a plan with `use-everything-up`
- **THEN** it says that a request fails before each switch at 100%, and none before a switch at the reset
