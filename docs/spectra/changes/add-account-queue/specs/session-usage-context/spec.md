## REMOVED Requirements

### Requirement: SessionStart hands over a question

**Reason**: Questions belong to the queue and are shown at a break.

**Migration**: "SessionStart tells the state of the queue".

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
