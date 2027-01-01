## MODIFIED Requirements

### Requirement: An account with a small plan is not proposed while a larger one can be used

Small SHALL be exactly the plans that cswap calls `Pro`, `Team` and `Free`. Every other plan SHALL count as larger, also with a 5-hour limit, and an account whose plan is not known SHALL be neither. When cswap would take an account with a small plan, after a rate limit without an account of a queue to name or in `cswap_switch_preview`, and there is an account with a larger plan and no reason against it, that one SHALL be proposed instead. The text SHALL then name both accounts with their plans and SHALL NOT say that cswap proposes it. Of several, the one whose week resets first SHALL be taken.

A reason against an account SHALL be one of these only: it is disabled in cswap; a queue would not offer it now (its usage is not known, a window is full, its week resets within an hour, a limit or a skip of the user keeps it back, or it is at the percentage at which the queue that has not ended would leave it, where without such a queue the usual percentage counts); or its window for one model, which a queue does not look at, is full and not over. An account that is marked as in use SHALL never be proposed.

When there is a reason against every account with a larger plan, the account with the small plan SHALL be proposed, and the text SHALL say that its plan is small and SHALL name each larger one with its reason, or say that there is none. When the user keeps the account with the small plan back, one with a larger plan SHALL be proposed all the same, with a notification; only when there is a reason against each of them, Claude SHALL be told what the user has set ("The user hears when no other account is offered", capability `account-limits`). When the accounts or the limits of the user cannot be read, or no account is marked as in use, nothing SHALL be chosen in place of cswap's choice.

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

#### Scenario: No larger one can be used

- **WHEN** there is a reason against every account with a larger plan
- **THEN** the account with the small plan is proposed, and the text says why

##### Example: Each reason

- **GIVEN** a in use, b with the plan Team, and c with the plan Ultra that is full, at its 5-hour limit, disabled, of unknown usage, skipped, at a limit of 60%, 30 minutes before its weekly reset, at 100% for Fable, or at 65% while a paused queue leaves at 60%
- **WHEN** cswap would take b
- **THEN** b is proposed with "Its plan is small (Team)", and the text names c with this reason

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

---
### Requirement: The skill agrees on a queue with the user

The `cswap-switch` skill SHALL tell Claude to read the recorded rules, to ask which accounts belong to the queue, to suggest the soonest weekly reset first, to ask which one is first when two reset at about the same time, and to keep an order that the user names. Claude SHALL leave accounts with a small plan (`Pro`, `Team`, `Free`) out of the queue that it suggests while there are larger ones, SHALL say so, and SHALL put one in when the user names it, when it is the account in use, and when there would be fewer than two accounts without it. Claude SHALL show the queue with its rules by `--dry-run` before it sets it. It SHALL say that the queue asks by default, and that going on without an answer means switches that nobody confirms.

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
- **THEN** it names the three small plans, and says to leave them out and to tell the user, and has the three exceptions
