## REMOVED Requirements

### Requirement: SessionStart hands over a question

**Reason**: Questions belong to the queue and are shown at a break.

**Migration**: "SessionStart tells the state of the queue".

## MODIFIED Requirements

### Requirement: SessionStart hands over reports of ended runs

After the accounts block, or after the line that replaces it when cswap cannot be read, the SessionStart hook SHALL add each report of a `switch-at` or of a queue that goes round once, when it has ended, and ask Claude to tell the user. Each report SHALL be shown at one session start only.

#### Scenario: Two sessions start

- **WHEN** a queue that goes round once has ended and two sessions start
- **THEN** one of them gets the report

##### Example: Only the first one

- **GIVEN** a report that the queue ended
- **WHEN** two sessions start one after the other
- **THEN** the first has the report after its accounts, and the second has only the accounts

## ADDED Requirements

### Requirement: SessionStart tells the state of the queue

When there is a queue, the SessionStart hook SHALL add its order, the next account, whether it is paused and why, and an open question, after the accounts block. It SHALL NOT mark a question as asked.

#### Scenario: An open question

- **WHEN** a question was shown in one session and a new session starts
- **THEN** Claude knows the question in the new session, and that the user may not have seen it

##### Example: A new session knows the open question

- **GIVEN** a queue of a and b with an open question
- **WHEN** a session starts
- **THEN** the context has the accounts block, the order and the question

#### Scenario: No queue

- **WHEN** there is no queue
- **THEN** the context is the same as before

##### Example: Nothing is added

- **GIVEN** no queue
- **WHEN** a session starts
- **THEN** the context has no line about a queue
