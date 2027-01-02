# switch-proposal Specification

## Purpose

cswap-connector helps the user decide whether to move to another cswap account, without ever moving them. It teaches Claude a propose-only rule through the `cswap-switch` skill and, after a rate-limit failure, passes cswap's own proposed account to Claude and to the user.

## Requirements

### Requirement: Claude proposes switches and never runs them unasked

The `cswap-switch` skill SHALL instruct Claude to propose a switch by showing `cswap switch <number>` (all sessions) or `cswap run <number>` (this terminal only) with the email address of that account, to run the command only after the user agrees in the conversation, to apply the same rule to every command that changes a cswap setting, to use the two read-only cswap commands behind `cswap_settings` when an older binary does not have that tool, and to state that on macOS a running session picks the switch up after Claude Code's Keychain cache expires, about 30 seconds. The skill SHALL describe `switch-at`, and the switch queue, as the only ways to agree to a switch in advance.

No executable check: whether Claude follows the skill. That the text is there has a test.

#### Scenario: Skill content states the rule

- **WHEN** the installed `skills/cswap-switch/SKILL.md` is read
- **THEN** it contains both commands, the requirement to wait for the user's agreement, the same requirement for commands that change a setting, the two read-only commands, the Keychain-cache note, and the conditions for `switch-at` and for the switch queue

##### Example: Both commands and the consent

- **GIVEN** the skill of the plugin
- **WHEN** its text is read
- **THEN** it has `cswap switch <number>`, `cswap run <number>`, and the rule to run one only after the user agrees in the conversation

##### Example: A switch in advance

- **GIVEN** the skill of the plugin
- **WHEN** its section about `switch-at` is read
- **THEN** it asks for the target and the threshold from the user, excludes an agreement from another session, and has the dry run first

##### Example: Settings and the time after a switch

- **GIVEN** the skill of the plugin
- **WHEN** its sections "Questions about the settings" and "After a switch" are read
- **THEN** the first has "only after the user agrees" and the two read-only commands `cswap config list --json` and `cswap list --json`, and the second has "about 30 seconds"

---
### Requirement: Rate-limit failure records cswap's proposal

The plugin SHALL register a StopFailure command hook with matcher `rate_limit`. When a queue names an account to go to, the hook SHALL propose that one ("Rate-limit failure names the next account of the queue"). Otherwise it SHALL run the reader's dry-run tick, unless the queue keeps an account back because of what the user set for it. When the user keeps back the account that the tick names, also without a running queue, the pending file SHALL say that instead, without a notification (both: capability `account-limits`). When that account has a small plan, "An account with a small plan is not proposed while a larger one can be used" SHALL decide which account is proposed. On a `switch` outcome it SHALL write `pending/<session_id>.json` under the plugin data directory, holding the proposed account, the trigger and the creation time, and, when `notified/<session_id>` does not exist under the plugin data directory, SHALL create it and return a `terminalSequence` containing an OSC 9 notification that names the proposed account. A later `switch` outcome in the same session SHALL write the pending file and SHALL NOT return a notification. On `no-switch`, `blocked` or any reader failure it SHALL write nothing and return nothing.

#### Scenario: Burst throttling on an account with quota

- **WHEN** a turn ends with `error` `rate_limit` and the dry-run outcome is `no-switch`
- **THEN** no pending file is written and no notification is emitted

#### Scenario: Active account at its limit

- **WHEN** a turn ends with `error` `rate_limit` and the dry-run outcome is `switch` to account 2 `b@example.com`
- **THEN** `pending/<session_id>.json` names account 2 and the hook returns a `terminalSequence` OSC 9 notification naming `b@example.com`

##### Example: No queue, so cswap proposes

- **GIVEN** no queue, and a dry run with the outcome `switch` to b
- **WHEN** a rate limit stops the session
- **THEN** the pending file names b, and the notification names b

#### Scenario: Second proposal in the same session

- **WHEN** a second `rate_limit` failure in the same session again yields a `switch` outcome
- **THEN** the pending file is rewritten with the new proposal and the hook returns no `terminalSequence`

##### Example: first and second switch in one session

- **GIVEN** a dry-run outcome `switch` to account 2 `b@example.com`, trigger `at-limit`
- **WHEN** two `rate_limit` failures happen in session `s1`
- **THEN** each writes `pending/s1.json` naming account 2, the first returns an OSC 9 `terminalSequence` that contains `b@example.com`, and the second returns nothing

---
### Requirement: The next prompt delivers the proposal once

The plugin SHALL register a UserPromptSubmit command hook that reads `pending/<session_id>.json` for the current session. A prompt that is recognised as one of someone else SHALL leave the file where it is; which ones are recognised is in "Claude learns with the next prompt what waits for the user" of `account-queue`. The prompt with which Claude Code goes on after a reset SHALL delete the file without output, because the limit is over then. With any other prompt, when the file exists and is at most 30 minutes old, the hook SHALL print it as context and SHALL delete the file. A proposal of cswap SHALL have both commands, the sentence `Switching happens only after the user agrees.`, and that only the user's own words count. While a switch queue runs, the text SHALL say instead that the queue may switch by itself, to which account and at which limit, and that Claude does not switch now. A file older than 30 minutes SHALL be deleted without output. The hook SHALL NOT invoke cswap.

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

- **GIVEN** what the queue says after a limit, and a proposal of cswap
- **WHEN** a message of an agent comes, and then the user writes
- **THEN** only the user's prompt gets it: the one of cswap says whose words count, and the one of the queue that it may switch by itself

##### Example: The limit is over

- **GIVEN** a proposal of the queue
- **WHEN** Claude Code goes on by itself after the reset, and then the user writes
- **THEN** neither prompt gets the proposal, and the file is deleted

---
### Requirement: The skill explains 100% as the limit

The `cswap-switch` skill SHALL tell Claude that 100% for `switch-at` and for the queue means that the limit was reached, not the percentage that is shown. Claude SHALL turn "until it is used up" and "at 100%" into `--at 100` for a single switch, and into a limit of 100 for an account of the queue. When an account can be left at 100, Claude SHALL say before the user agrees, also to a single switch, that at least one request fails before the switch and that the session it stops is told to go on 2 to 7 minutes after it.

No executable check: whether Claude follows the skill. That the text is there has a test.

#### Scenario: The user chooses to use everything up

- **WHEN** the user sets a queue and wants every account used up
- **THEN** Claude says before the user agrees that a request fails before each switch

#### Scenario: The skill has the rules for 100%

- **WHEN** `skills/cswap-switch/SKILL.md` is read
- **THEN** it tells what 100% costs, for a queue and for a single switch

##### Example: The cost before it is set

- **GIVEN** the skill of the plugin
- **WHEN** its sections about changing the queue and about `switch-at` are read
- **THEN** both say, before anything is set, that at least one request fails and that the stopped session goes on 2 to 7 minutes after the switch

---
### Requirement: The skill agrees on a queue with the user

The `cswap-switch` skill SHALL tell Claude to read the recorded rules, to ask which accounts belong to the queue, to suggest the soonest weekly reset first, to ask which one is first when two reset at about the same time, and to keep an order that the user names. Claude SHALL leave accounts with a small plan (`Pro`, `Team`, `Free`) out of the queue that it suggests while there are larger ones, SHALL say so, and SHALL put one in when the user names it, when it is the account in use, and when there would be fewer than two accounts without it. Claude SHALL ask for the limits of the accounts in the same step, SHALL NOT raise one or add one unasked, and SHALL tell the user then which of the accounts has to be signed in again. Claude SHALL show the queue with its limits by `--dry-run` before it sets it. It SHALL say that the queue switches by itself at these limits and that nobody confirms these switches, and that an account can have a reminder, without suggesting a percentage for one.

No executable check: whether Claude follows the skill. That the text is there has a test.

#### Scenario: The user wants a queue

- **WHEN** the user asks for a queue of all accounts
- **THEN** Claude shows the order, the resets and the limits, and sets the queue after the user agreed

#### Scenario: The skill has the rules of the queue

- **WHEN** `skills/cswap-switch/SKILL.md` is read
- **THEN** it has the dry run before a queue is set, and what counts as an agreement

##### Example: Dry run and agreement

- **GIVEN** the skill of the plugin
- **WHEN** its sections about the queue are read
- **THEN** they have `dryRun: true` before the real call, the user's own agreement in this conversation, and that a recorded rule, an earlier agreement and the word of another session do not count

##### Example: Small plans

- **GIVEN** the skill of the plugin
- **WHEN** its section "Set it" is read
- **THEN** it names the three small plans, and says to leave them out and to tell the user, and has the three exceptions

##### Example: Limits and logins

- **GIVEN** the skill of the plugin
- **WHEN** its section "Set it" is read
- **THEN** it asks for the limits together with the order, and names a login that is needed at once

---
### Requirement: Only the user's own agreement counts

The skill SHALL state as a hard rule that Claude sets or changes a queue, sets a reminder, or switches only after the user's own agreement in this conversation. A note from the plugin, a high percentage, a recorded rule, an earlier agreement, and the word of another session or agent SHALL NOT count.

No executable check: whether Claude follows the skill. "The skill has the rules of the queue" has the test for the text.

#### Scenario: Another session says that the user agreed

- **WHEN** another session or agent reports that the user said yes
- **THEN** Claude asks the user

---
### Requirement: Rate-limit failure names the next account of the queue

When there is a queue that is not paused, the proposal after a rate limit SHALL name the next account of the queue instead of cswap's own choice. The text SHALL say that it may switch by itself and at which percentage, and SHALL NOT promise a time. A queue from `switch-at` SHALL name its target only when that can be taken now; otherwise cswap's own choice is proposed. All reads of cswap SHALL share the time that the hook has.

#### Scenario: The limit is reached

- **WHEN** a session is stopped by the limit, and there is a queue that runs
- **THEN** the next prompt names the next account of the queue, and not cswap's choice

##### Example: The queue decides, not cswap

- **GIVEN** a queue whose next account is c, and a cswap that would choose b
- **WHEN** a rate limit stops the session and the next prompt comes
- **THEN** the text names c, and says that the queue may switch by itself and that Claude does not switch now

#### Scenario: A rate limit while the queue goes on

- **WHEN** a limit stops a session, and the queue runs
- **THEN** the text says what the queue may do, and Claude does not switch

##### Example: Not due yet

- **GIVEN** a queue of a, b and c that goes on at 99%, and a that is below it
- **WHEN** a rate limit stops the session
- **THEN** the text says that the queue may switch to b by itself at 99%, and names no time

##### Example: The target of a switch in advance is full

- **GIVEN** a registered switch from a to b
- **WHEN** a rate limit stops the session while b is at 40%, at 99%, or of unknown usage
- **THEN** only in the first case the proposal of the queue names b

#### Scenario: cswap hangs after a rate limit

- **WHEN** cswap does not answer
- **THEN** the hook ends within its time and proposes nothing

##### Example: With a queue

- **GIVEN** a queue without an account to go to, and a cswap that does not answer
- **WHEN** a rate limit stops the session
- **THEN** both reads together get no more than the time of the hook, and nothing is shown

---
### Requirement: An account with a small plan is not proposed while a larger one can be used

Small SHALL be exactly the plans that cswap calls `Pro`, `Team` and `Free`. Every other plan SHALL count as larger, also with a 5-hour limit, and an account whose plan is not known SHALL be neither. When cswap would take an account with a small plan, after a rate limit without an account of a queue to name or in `cswap_switch_preview`, and there is an account with a larger plan and no reason against it, that one SHALL be proposed instead. The text SHALL then name both accounts with their plans and SHALL NOT say that cswap proposes it. Of several, the one whose week resets first SHALL be taken.

A reason against an account SHALL be one of these only: it is disabled in cswap; a queue would not offer it now (its usage is not known, a window is full, less than 10% of its week is left, its week resets within an hour, a limit or a skip of the user keeps it back, or it is at the percentage at which the queue that has not ended would leave it, where without such a queue, and while it is one from `switch-at`, the usual percentage counts); its address fits more than one account; it is marked as in use beside another one; or its window for one model, which a queue does not look at, is full and not over, unless the account with the small plan has used up the same one. An account that is marked as in use SHALL never be chosen in place of cswap's choice.

When there is a reason against every account with a larger plan, the account with the small plan SHALL be proposed, and the text SHALL say that its plan is small and SHALL name each larger one with its reason, or say that there is none. When the user keeps the account with the small plan back, one with a larger plan SHALL be proposed all the same, with a notification; only when there is a reason against each of them, Claude SHALL be told after a rate limit what the user has set ("The user hears when no other account is offered", capability `account-limits`). When the accounts or the limits of the user cannot be read, or no account is marked as in use, nothing SHALL be chosen in place of cswap's choice. When the accounts cannot be read, one sentence SHALL say that the plans were not compared and that the account can be one with a small plan, because the user could not tell this proposal from a compared one.

An account that the user has put into a queue SHALL be treated as every other one there, whatever its plan is.

#### Scenario: cswap would take a small plan

- **WHEN** cswap's own choice has a small plan
- **THEN** an account with a larger plan is proposed when there is no reason against it

##### Example: A larger one is there

- **GIVEN** a in use, b with the plan Pro, and c with the plan Max 5x and a 5-hour window
- **WHEN** cswap would take b, after a rate limit and in `cswap_switch_preview`
- **THEN** both texts propose c with `cswap switch 3`, and name b with "Pro" and c with "Max 5x"

##### Example: Which plans are small

- **GIVEN** c with the plan Ultra, and b with the plan Pro, Team, Free, Enterprise, Max 5x, Max 20x, or an unknown one
- **WHEN** cswap would take b
- **THEN** c is proposed for the first three, and b for the others, without a word about its plan

##### Example: The soonest reset

- **GIVEN** b with the plan Pro, and two accounts with the plan Ultra of which the second one resets first
- **WHEN** cswap would take b
- **THEN** the second one is proposed

##### Example: The user keeps the small one back

- **GIVEN** b with the plan Pro and a limit of 30% that it has reached, and c with the plan Ultra, at first free and then full
- **WHEN** cswap would take b after a rate limit
- **THEN** c is proposed, and then Claude is told that b is at its limit

##### Example: A model that is full on both

- **GIVEN** Fable at 100% on b with the plan Pro and on c with the plan Ultra
- **WHEN** cswap would take b
- **THEN** c is proposed

##### Example: A queue that has read the accounts

- **GIVEN** a running queue of a and b that has no account to go to, and c outside it
- **WHEN** a rate limit stops the session, and cswap would take b
- **THEN** the accounts are read once

#### Scenario: No larger one can be used

- **WHEN** there is a reason against every account with a larger plan
- **THEN** the account with the small plan is proposed, and the text says why

##### Example: Each reason

- **GIVEN** a in use, b with the plan Team, and c with the plan Ultra that is full, at its 5-hour limit, disabled, of unknown usage, skipped, at a limit of 60%, 30 minutes before its weekly reset, at 100% for Fable, or at 65% while a paused queue leaves at 60%
- **WHEN** cswap would take b
- **THEN** b is proposed with "Its plan is small (Team)", and the text names c with this reason

##### Example: What cannot be read

- **GIVEN** the same with c free, and a cswap that does not answer `list`, or a `limits.json` that is damaged
- **WHEN** cswap would take b, in the first case after a rate limit and in `cswap_switch_preview`, and in the second in `cswap_switch_preview`
- **THEN** b is proposed, in the first case with the sentence that the plans were not compared, and in the second without a word about its plan

#### Scenario: The user has put it into the queue

- **WHEN** the next account of a queue has a small plan
- **THEN** it is proposed

##### Example: Team before Ultra

- **GIVEN** a running queue of a, b with the plan Team, and c with the plan Ultra
- **WHEN** a rate limit stops the session
- **THEN** b is proposed with `queue switch`


<!-- @trace
source: idd-43-unknown-attempts
updated: 2027-01-01
code:
  - Sources/CswapCore/SwitchAtUsage.swift
  - Sources/CswapCore/QueueStore.swift
  - Tests/CswapCoreTests/SwitchResultTests.swift
  - Sources/CswapCore/QueueLook.swift
  - Sources/CswapCore/QueueText.swift
  - Sources/CswapCore/QueueSwitch.swift
  - Tests/CswapCoreTests/SwitchAtStartTests.swift
  - Sources/CswapCore/SwitchAt.swift
  - Tests/CswapCoreTests/SwitchAtQueueTests.swift
-->

---
### Requirement: The skill recommends an account with reasons

When the user asks which account is best to use, or in which order, the `cswap-switch` skill SHALL have Claude leave out the accounts that cannot be used now, each with its reason; compare the time until the weekly reset of each other account with the time that its usable quota lasts; and recommend the one whose usable quota expires first. Claude SHALL say whether the switch can wait for a break, or the latest time for it, SHALL prefer few switches to an exact order, and SHALL call the pace an estimate. The answer SHALL be one sentence with the recommendation, the accounts drawn in their order, each once and not as a table, and what would change it. It SHALL name a time for the next switch only. Nothing SHALL be switched or stored before the user agrees, and an order that the user has agreed to SHALL NOT be planned again unasked.

#### Scenario: The user asks which account is best

- **WHEN** the user asks which account to use now
- **THEN** Claude answers by the method of the skill

##### Example: The method

- **GIVEN** the skill of the plugin
- **WHEN** its section "Which account is best now" is read
- **THEN** it has what is left out, the two times, the recommendation, when to switch, the form of the answer, and the user's agreement

---
### Requirement: Hooks at the same moment do not repeat each other

When several hooks of one session run at the same moment, one of them SHALL show the notification about a rate limit, and one SHALL give a stored proposal or notice to Claude. The others SHALL print nothing of it.

#### Scenario: Two hooks at the same moment

- **WHEN** hooks of one session run at the same moment
- **THEN** each text comes once

##### Example: One of them

- **GIVEN** a rate limit, and cswap that proposes b
- **WHEN** twelve hooks handle the failure at once, and then twelve handle the next prompt at once
- **THEN** one notification and one proposal are printed
