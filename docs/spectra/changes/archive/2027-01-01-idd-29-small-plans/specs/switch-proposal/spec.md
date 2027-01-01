## MODIFIED Requirements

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
### Requirement: The skill agrees on a queue with the user

The `cswap-switch` skill SHALL tell Claude to read the recorded rules, to ask which accounts belong to the queue, to suggest the soonest weekly reset first, to ask which one is first when two reset at about the same time, and to keep an order that the user names. Claude SHALL leave accounts with a small plan (`Pro`, `Team`, `Free`) out of the queue that it suggests while there are larger ones, SHALL say so, and SHALL put one in when the user names it. Claude SHALL show the queue with its rules by `--dry-run` before it sets it. It SHALL say that the queue asks by default, and that going on without an answer means switches that nobody confirms.

No executable check: whether Claude follows the skill. That the text is there has a test.

#### Scenario: The user wants a queue

- **WHEN** the user asks for a queue of all accounts
- **THEN** Claude shows the order, the resets and the rules, and sets the queue after the user agreed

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
- **THEN** it names the three small plans, and says to leave them out and to tell the user

---
## ADDED Requirements

### Requirement: An account with a small plan is not proposed while a larger one can be used

Small SHALL be exactly the plans that cswap calls `Pro`, `Team` and `Free`. Every other plan SHALL count as larger, also with a 5-hour limit, and an account whose plan is not known SHALL be neither. When cswap would take an account with a small plan, after a rate limit without an account of a queue to name or in `cswap_switch_preview`, and an account with a larger plan can be used, that one SHALL be proposed instead. The text SHALL then name both accounts with their plans and SHALL NOT say that cswap proposes it. Of several, the one whose week resets first SHALL be taken.

An account can be used when a queue with the usual rules would offer it: it is not in use and not disabled, its usage is known, enough of both windows is left, and neither a limit nor a skip of the user keeps it back. When there is none, the account with the small plan SHALL be proposed, and the text SHALL say that its plan is small and that no larger one can be used. When the accounts or the limits of the user cannot be read, cswap's choice SHALL be passed on as it is.

An account that the user has put into a queue SHALL be treated as every other one there, whatever its plan is.

#### Scenario: cswap would take a small plan

- **WHEN** cswap's own choice has a small plan
- **THEN** an account with a larger plan is proposed when one can be used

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

#### Scenario: No larger one can be used

- **WHEN** every account with a larger plan is used up, disabled, unknown, or kept back by the user
- **THEN** the account with the small plan is proposed, and the text says why

##### Example: Each reason

- **GIVEN** a in use, b with the plan Team, and c with the plan Ultra that is full, at its 5-hour limit, disabled, of unknown usage, skipped, or at a limit of 60%
- **WHEN** cswap would take b
- **THEN** b is proposed with "Its plan is small (Team)", and c is not

##### Example: What cannot be read

- **GIVEN** the same with c free, and a cswap that does not answer `list`, or a `limits.json` that is damaged
- **WHEN** cswap would take b in `cswap_switch_preview`
- **THEN** b is proposed without a word about its plan

#### Scenario: The user has put it into the queue

- **WHEN** the next account of a queue has a small plan
- **THEN** it is proposed

##### Example: Team before Ultra

- **GIVEN** a running queue of a, b with the plan Team, and c with the plan Ultra
- **WHEN** a rate limit stops the session
- **THEN** b is proposed with `queue switch`
