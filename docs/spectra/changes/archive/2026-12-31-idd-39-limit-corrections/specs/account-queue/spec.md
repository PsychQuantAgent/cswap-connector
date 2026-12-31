## MODIFIED Requirements

### Requirement: Showing the queue is always possible

`queue show` SHALL print the accounts in order, each with its number in cswap unless its shown name has it already, which one is in use, what is left, the reset in local time, the next account, an open question, whether the queue is paused and why, the rules and the last switches. It SHALL say when the usage was read. Usage that is stored and at most 5 minutes old SHALL be shown without reading cswap. Older usage SHALL be read again once, and so SHALL newer usage while it is not known whether a switch worked. When that fails, the stored usage SHALL be shown with its time and the reason, and the exit code SHALL still be 0. When a queue that goes on without an answer runs and has lost its LaunchAgent, it SHALL say that; for a paused queue the pause is the reason. Without a queue, it SHALL say so and how to set one.

#### Scenario: cswap does not answer

- **WHEN** cswap cannot be read
- **THEN** the order, the rules and the last known usage are shown

##### Example: The stored usage with its time

- **GIVEN** a queue of a and b whose usage was read at 12:00, and a cswap that does not answer
- **WHEN** `queue show` runs at 12:06
- **THEN** it exits 0, lists a and b with what was left, and says `Usage as of 12:00` and why it is not newer

#### Scenario: The place is not the number

- **WHEN** an account has another place in the queue than in cswap
- **THEN** both are shown, and they cannot be mistaken for each other

##### Example: Account 3 comes first

- **GIVEN** a queue of the accounts 3, 1 and 2
- **WHEN** `queue show` runs
- **THEN** the first line is `1. c@example.com  account 3`, and an account that is shown as `a@example.com (account 3)` has no second `account 3`

#### Scenario: Read a moment ago

- **WHEN** the stored usage is at most 5 minutes old
- **THEN** cswap is not read

##### Example: Four minutes and six

- **GIVEN** a queue whose usage was just read
- **WHEN** `queue show` runs after 4 minutes and again after 6
- **THEN** only the second one reads cswap

#### Scenario: No queue

- **WHEN** there is no queue
- **THEN** the output says so and how to set one

##### Example: How to begin

- **GIVEN** no queue
- **WHEN** `queue show` runs
- **THEN** it exits 0 and names `queue set`

#### Scenario: The result of a switch is open

- **WHEN** `queue show` runs while it is not known whether the last switch worked
- **THEN** it reads cswap, whatever the age of the stored usage is

##### Example: Named at once

- **GIVEN** `cswap switch b` worked, and cswap could not be read after it
- **WHEN** `queue show` runs in the same minute
- **THEN** it names b as the account in use

#### Scenario: The LaunchAgent is gone

- **WHEN** a queue that goes on without an answer has no LaunchAgent
- **THEN** a running one says so, and a paused one does not

##### Example: Paused and resumed

- **GIVEN** a paused queue that goes on, without its LaunchAgent
- **WHEN** it is shown, resumed, and shown again after the LaunchAgent was lost once more
- **THEN** only the second answer names the LaunchAgent
