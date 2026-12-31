## MODIFIED Requirements

### Requirement: cswap_queue_change does what the command does

`cswap_queue_change` SHALL take one of the actions `set`, `add`, `remove`, `move`, `skip`, `limit`, `rules`, `undo`, `pause`, `resume` and `stop`, and `dryRun` for the first eight. It SHALL use the code and the lock of the command, and SHALL return the queue before and after. The same call twice can change the queue twice, so the tool SHALL NOT be marked as idempotent. Input that does not fit, also a parameter that is `null` or a number of any size, SHALL be an error of the tool with one sentence that says what is wrong. Going on without an answer SHALL have a parameter of its own, and its description SHALL say that it is only for a user who said this clearly in the conversation. The answer SHALL say in plain words that later switches are then made without asking, and at which percentage.

#### Scenario: An account is moved

- **WHEN** Claude passes `move` with an account and a position
- **THEN** the answer shows both orders, and no account is switched

##### Example: Moved to the second place

- **GIVEN** a queue of a, b and c
- **WHEN** `move` is called with c and position 2
- **THEN** the answer shows a, b, c before and a, c, b after, and cswap got no `switch`

#### Scenario: Wrong input

- **WHEN** a parameter is missing, unknown or belongs to another action
- **THEN** the tool returns an error with one sentence, and nothing is stored

##### Example: Move without a position

- **GIVEN** a queue of a and b
- **WHEN** `move` is called without a position
- **THEN** `isError` is true, the text names `position`, and the order is the same

##### Example: A place far outside the list

- **GIVEN** a queue of three accounts
- **WHEN** `move` is called with the smallest whole number, -1, 0, 4 and the largest whole number
- **THEN** each answer says that the place must be from 1 to 3, and the server goes on

##### Example: An empty value

- **GIVEN** a queue of a, b and c
- **WHEN** `add` is called with `position: null`, `rules` with `leaveAt: null`, or `set` with `dryRun: null`
- **THEN** each is an error, and nothing is stored

#### Scenario: Going on without an answer

- **WHEN** Claude passes `goOnWithoutAnswer: true`
- **THEN** the answer says that the queue switches without asking from now on

##### Example: Said in plain words

- **GIVEN** a queue that waits
- **WHEN** `rules` is called with `goOnWithoutAnswer: true` and `dryRun: true`
- **THEN** the answer says that later switches are made without asking, and nothing is stored

##### Example: The percentage is named

- **GIVEN** a queue that leaves an account at 98%, and one that leaves it at the limit
- **WHEN** `rules` is called with `goOnWithoutAnswer: true`
- **THEN** the answer names 98%, or 100% with the limit

#### Scenario: A limit, a skip and the way back

- **WHEN** Claude passes `limit`, `skip` or `undo`
- **THEN** the answer shows the queue before and after, and no account is switched

##### Example: All three

- **GIVEN** a queue of a, b and c that waits
- **WHEN** `limit` is called with b, `limitAt: 85`, `lastDayAt: 95`, then `skip` with c, then `undo`
- **THEN** b has a limit of 85% and 95%, c is skipped and then not any more, and cswap got no `switch`

##### Example: A limit without a number

- **GIVEN** a queue of a and b
- **WHEN** `limit` is called with b alone, and with both `limitAt: 85` and `noLimit: true`
- **THEN** each is an error that names `limitAt`, and nothing is stored

