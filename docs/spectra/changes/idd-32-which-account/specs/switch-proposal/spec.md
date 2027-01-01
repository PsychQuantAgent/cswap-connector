## MODIFIED Requirements

### Requirement: The skill agrees on a queue with the user

The `cswap-switch` skill SHALL tell Claude to read the recorded rules, to ask which accounts belong to the queue, to suggest the soonest weekly reset first, to ask which one is first when two reset at about the same time, and to keep an order that the user names. Claude SHALL leave accounts with a small plan (`Pro`, `Team`, `Free`) out of the queue that it suggests while there are larger ones, SHALL say so, and SHALL put one in when the user names it, when it is the account in use, and when there would be fewer than two accounts without it. Claude SHALL ask for the limits of the accounts in the same step, SHALL NOT raise one or add one unasked, and SHALL tell the user then which of the accounts has to be signed in again. Claude SHALL show the queue with its rules by `--dry-run` before it sets it. It SHALL say that the queue asks by default, and that going on without an answer means switches that nobody confirms.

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

##### Example: Limits and logins

- **GIVEN** the skill of the plugin
- **WHEN** its section "Set it" is read
- **THEN** it asks for the limits together with the order, and names a login that is needed at once

---
## ADDED Requirements

### Requirement: The skill recommends an account with reasons

When the user asks which account is best to use, or in which order, the `cswap-switch` skill SHALL have Claude leave out the accounts that cannot be used now, each with its reason; compare the time until the weekly reset of each other account with the time that its usable quota lasts; and recommend the one whose usable quota expires first. Claude SHALL say whether the switch can wait for a break, or the latest time for it, SHALL prefer few switches to an exact order, and SHALL call the pace an estimate. The answer SHALL be one sentence with the recommendation, the accounts drawn in their order, each once and not as a table, and what would change it. It SHALL name a time for the next switch only. Nothing SHALL be switched or stored before the user agrees, and an order that the user has agreed to SHALL NOT be planned again unasked.

#### Scenario: The user asks which account is best

- **WHEN** the user asks which account to use now
- **THEN** Claude answers by the method of the skill

##### Example: The method

- **GIVEN** the skill of the plugin
- **WHEN** its section "Which account is best now" is read
- **THEN** it has what is left out, the two times, the recommendation, when to switch, the form of the answer, and the user's agreement
