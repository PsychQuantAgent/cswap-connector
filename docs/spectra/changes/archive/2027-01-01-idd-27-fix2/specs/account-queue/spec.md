## MODIFIED Requirements

### Requirement: A look in the background holds up nobody

A look in the background SHALL read cswap without the lock of the queue, with 30 seconds for each read, also for the one after its own switch, so that a command of the user does not wait for it. When the queue that is stored has changed until the read is done, by the user or by a reading of someone else, the list SHALL NOT be used: the look SHALL end when it is not due any more, and otherwise read the accounts again with the lock and go by that. Before it switches, or ends a `switch-at` because of what the list says, it SHALL read the accounts again with the lock, and decide by that. It need not do so when the list shows that someone has switched by hand, or when the end time of the `switch-at` has come.

#### Scenario: A slow background look

- **WHEN** something changes while a look in the background reads cswap
- **THEN** what has changed counts

##### Example: A command of the user meanwhile

- **GIVEN** a queue that goes on with a at 98%
- **WHEN** the user pauses the queue during the read of a look
- **THEN** the command works at once, the queue is paused, and nothing is switched

##### Example: A switch by hand meanwhile

- **GIVEN** the same
- **WHEN** the user switches to c by hand right after the first read
- **THEN** the second read finds it, the queue is paused, and nothing is switched

##### Example: A switch of the user meanwhile

- **GIVEN** a queue that goes on with a at 90%
- **WHEN** the user switches to c with the queue during the read of a look
- **THEN** the queue goes on with c, and does not say that someone switched by hand

##### Example: Another reading meanwhile

- **GIVEN** a queue that goes on with a at 98%
- **WHEN** a hook reads cswap and stores the usage during the read of a look
- **THEN** the look reads again and switches to b; it does not when the week of a has ended meanwhile

##### Example: A login meanwhile

- **GIVEN** b needs a login, and the user was reminded of it
- **WHEN** the user signs in to b and a hook stores that during the read of a look
- **THEN** b stays signed in, and no reminder comes

##### Example: The target is back

- **GIVEN** a registered switch from a to b, a at 96%, and a list without b
- **WHEN** b is in cswap again right after that read
- **THEN** the switch is made
