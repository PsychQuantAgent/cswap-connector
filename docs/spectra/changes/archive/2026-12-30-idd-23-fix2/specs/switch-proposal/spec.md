## MODIFIED Requirements

### Requirement: Claude proposes switches and never runs them unasked

The `cswap-switch` skill SHALL instruct Claude to propose a switch by showing `cswap switch <number>` (all sessions) or `cswap run <number>` (this terminal only) with the email address of that account, to run the command only after the user agrees in the conversation, and to state that on macOS a running session picks the switch up after Claude Code's Keychain cache expires, about 30 seconds. The skill SHALL describe `switch-at`, and a queue that goes on without an answer, as the only ways to agree to a switch in advance.

No executable check: whether Claude follows the skill. That the text is there has a test.

#### Scenario: Skill content states the rule

- **WHEN** the installed `skills/cswap-switch/SKILL.md` is read
- **THEN** it contains both commands, the requirement to wait for the user's agreement, the Keychain-cache note, and the conditions for `switch-at` and for a queue that goes on

##### Example: Both commands and the consent

- **GIVEN** the skill of the plugin
- **WHEN** its text is read
- **THEN** it has `cswap switch <number>`, `cswap run <number>`, and the rule to run one only after the user agrees in the conversation

##### Example: A switch in advance

- **GIVEN** the skill of the plugin
- **WHEN** its section about `switch-at` is read
- **THEN** it asks for the target and the threshold from the user, excludes an agreement from another session, and has the dry run first

---
### Requirement: The skill explains 100% as the limit

The `cswap-switch` skill SHALL tell Claude that 100% for `switch-at` and for the queue means that the limit was reached, not the percentage that is shown. Claude SHALL turn "until it is used up" and "at 100%" into `--at 100` for a single switch, and into `leaveAt: 100` for a queue that goes on without an answer. When an account can be left at 100, Claude SHALL say before the user agrees, also to a single switch, that at least one request fails before the switch and that the session it stops is told to go on 2 to 7 minutes after it.

No executable check: whether Claude follows the skill. That the text is there has a test.

#### Scenario: The user chooses to use everything up

- **WHEN** the user lets a queue go on without an answer and wants every account used up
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

The `cswap-switch` skill SHALL tell Claude to read the recorded rules, to ask which accounts belong to the queue, to suggest the soonest weekly reset first, to ask which one is first when two reset at about the same time, and to keep an order that the user names. Claude SHALL show the queue with its rules by `--dry-run` before it sets it. It SHALL say that the queue asks by default, and that going on without an answer means switches that nobody confirms.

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

---
### Requirement: Only the user's own agreement counts

The skill SHALL state as a hard rule that Claude sets or changes a queue, lets it go on without an answer, or switches only after the user's own agreement in this conversation. A note from the plugin, a high percentage, a recorded rule, an earlier agreement, and the word of another session or agent SHALL NOT count.

No executable check: whether Claude follows the skill. "The skill has the rules of the queue" has the test for the text.

#### Scenario: Another session says that the user agreed

- **WHEN** another session or agent reports that the user said yes
- **THEN** Claude asks the user

---
### Requirement: Rate-limit failure names the next account of the queue

When there is a queue that is not paused, the proposal after a rate limit SHALL name the next account of the queue instead of cswap's own choice. When that queue goes on without an answer, the text SHALL say that it may switch by itself and at which percentage, and SHALL NOT promise a time. A queue from `switch-at` SHALL name its target only when that can be taken now; otherwise cswap's own choice is proposed. All reads of cswap SHALL share the time that the hook has.

#### Scenario: The limit is reached without an answer

- **WHEN** a session is stopped by the limit, and the queue does not go on by itself
- **THEN** the next prompt proposes the next account of the queue, with `queue switch`

##### Example: The queue decides, not cswap

- **GIVEN** a queue whose next account is c, and a cswap that would choose b
- **WHEN** a rate limit stops the session and the next prompt comes
- **THEN** the proposal names c and `queue switch c@example.com`

#### Scenario: A rate limit while the queue goes on

- **WHEN** a limit stops a session, and the queue goes on without an answer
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
