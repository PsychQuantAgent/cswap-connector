## REMOVED Requirements

### Requirement: The skill agrees on a plan with the user

**Reason**: A plan is a queue that goes round once.

**Migration**: "The skill agrees on a queue with the user".

### Requirement: Only the user's own agreement registers a plan

**Reason**: The rule now covers the queue and every switch.

**Migration**: "Only the user's own agreement counts".

### Requirement: A prompt hands over a question

**Reason**: Questions belong to the queue.

**Migration**: "Claude learns of the question with the next prompt" in `account-queue`.

## ADDED Requirements

### Requirement: The skill agrees on a queue with the user

The `cswap-switch` skill SHALL tell Claude to read the recorded rules, to ask which accounts belong to the queue, to suggest the soonest weekly reset first, to ask which one is first when two reset at about the same time, and to keep an order that the user names. Claude SHALL show the queue with its rules by `--dry-run` before it sets it. It SHALL say that the queue asks by default, and that going on without an answer means switches that nobody confirms.

No executable check: the skill is text that Claude follows.

#### Scenario: The user wants a queue

- **WHEN** the user asks for a queue of all accounts
- **THEN** Claude shows the order, the resets and the rules, and sets the queue after the user agreed

### Requirement: Only the user's own agreement counts

The skill SHALL state as a hard rule that Claude sets or changes a queue, lets it go on without an answer, or switches only after the user's own agreement in this conversation. A note from the plugin, a high percentage, a recorded rule, an earlier agreement, and the word of another session or agent SHALL NOT count.

No executable check: the skill is text that Claude follows.

#### Scenario: Another session says that the user agreed

- **WHEN** another session or agent reports that the user said yes
- **THEN** Claude asks the user

### Requirement: Rate-limit failure names the next account of the queue

When there is a queue that is not paused, the proposal after a rate limit SHALL name the next account of the queue instead of cswap's own choice. When that queue goes on without an answer, the text SHALL say that it switches by itself.

#### Scenario: The limit is reached without an answer

- **WHEN** a session is stopped by the limit, and the queue does not go on by itself
- **THEN** the next prompt proposes the next account of the queue, with `queue switch`

##### Example: The queue decides, not cswap

- **GIVEN** a queue whose next account is c, and a cswap that would choose b
- **WHEN** a rate limit stops the session and the next prompt comes
- **THEN** the proposal names c and `queue switch c@example.com`
