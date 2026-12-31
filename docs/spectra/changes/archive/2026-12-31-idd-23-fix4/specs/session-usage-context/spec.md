## MODIFIED Requirements

### Requirement: SessionStart tells the state of the queue

When there is a queue, the SessionStart hook SHALL add its order, the next account, whether it is paused and why, and an open question, after the accounts block. It SHALL NOT mark a question as asked. For a queue that goes on without an answer and is paused or has a new order, it SHALL say that the queue switches by itself after an agreement, at which percentage, and which tool asks the user. While the queue is paused, the text about a new order SHALL say that the queue stays paused, and SHALL NOT promise a dialog or a switch.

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

#### Scenario: A queue that goes on is paused

- **WHEN** a queue that goes on without an answer is paused, and a new session starts
- **THEN** Claude knows what an agreement to `resume` means

##### Example: The tool and the percentage

- **GIVEN** a queue that goes on, leaves an account at 98%, and is paused
- **WHEN** a session starts
- **THEN** the context names `cswap_queue_change`, `resume` and 98%

##### Example: With a new order

- **GIVEN** a queue that goes on, that has a new order and is paused
- **WHEN** a session starts
- **THEN** the context names the dialog for `resume` only, and says that a new order leaves the queue paused
