## MODIFIED Requirements

### Requirement: Showing the queue is always possible

`queue show` SHALL draw the accounts as a line (see "The queue is drawn as a line"), each with its number in cswap unless its shown name has it already, which one is in use, what is used, the reset in local time, the next account, an open question, whether the queue is paused and why, the rules and the last switches. It SHALL say when the usage was read. Usage that is stored and at most 5 minutes old SHALL be shown without reading cswap. Older usage SHALL be read again once, and so SHALL newer usage while it is not known whether a switch worked. When that fails, the stored usage SHALL be shown with its time and the reason, and the exit code SHALL still be 0. When a queue that goes on without an answer runs and has lost its LaunchAgent, it SHALL say that; for a paused queue the pause is the reason. Without a queue, it SHALL say so and how to set one.

#### Scenario: cswap does not answer

- **WHEN** cswap cannot be read
- **THEN** the order, the rules and the last known usage are shown

##### Example: The stored usage with its time

- **GIVEN** a queue of a and b whose usage was read at 12:00, and a cswap that does not answer
- **WHEN** `queue show` runs at 12:06
- **THEN** it exits 0, shows a and b with what was used, and says `Usage as of 12:00` and why it is not newer

#### Scenario: The place is not the number

- **WHEN** an account has another place in the queue than in cswap
- **THEN** both are shown, and they cannot be mistaken for each other

##### Example: Account 3 comes first

- **GIVEN** a queue of the accounts 3, 1 and 2
- **WHEN** `queue show` runs
- **THEN** the line of c begins with `Next (1st)` and has `3 c@example.com`, that of a, which is in use, has `In use (2nd)`, that of b begins with `3rd`, and an account that is shown as `a@example.com (account 3)` has no `3` in front of it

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

---
## ADDED Requirements

### Requirement: The queue is drawn as a line

The accounts SHALL be drawn below each other in three parts: the one in use, those that wait, in their order, and below a heading those that rest. An account rests when the queue does not offer it, except when only its usage is unknown: then it waits. Each account that waits SHALL have its place in the list: `Next` for the one that is taken next, and otherwise a word such as `3rd`. `In use` stands for the first place and `Next` for the second; when an account has another place, it SHALL be added, as in `In use (2nd)`. An arrow SHALL lead from each account to the one that waits after it.

The account in use and those that wait SHALL have a bar of 20 places for the week: what is used, what may still be used, a mark where the account is left, and what stays unused behind it. Beside it SHALL stand the percentage that is used and the one at which the account is left, or that it may be used up. One text below the account SHALL say what changes later: when its limit rises, whether its limit is only for this week, its weekly reset, and a 5-hour window that is at 95% or more. When nothing of this is known, there SHALL be no such text.

An account that rests SHALL have the reason, and when and at which place it comes back, as far as this is known. The time SHALL follow from the same rule that offers an account. An account comes back at the end after its weekly reset, and at its place when its 5-hour window ends or its limit rises.

When a line would be longer than 80 characters, an account SHALL be shown by the part of its address before the `@`, if no other account of cswap has the same part. In a queue that has ended no account rests and none is next. The JSON SHALL NOT change with the drawing.

#### Scenario: Accounts that wait and rest

- **WHEN** some accounts of the queue are offered and others are not
- **THEN** the first ones wait in the line, and the others stand below it

##### Example: Three parts

- **GIVEN** a in use at 50%, b full, and c at 20%
- **WHEN** the queue is shown
- **THEN** c is next with `Next (3rd)`, and b stands below the heading of those that rest, with "full" and "back" with its weekly reset and "at the end"

##### Example: Unknown usage

- **GIVEN** a in use, b with unknown usage, and c at 20%
- **WHEN** the queue is shown
- **THEN** b waits as `2nd` with "usage unknown", c is `Next (3rd)`, and nobody rests

#### Scenario: The bar

- **WHEN** the usage of an account is known
- **THEN** the bar shows it, and where the account is left

##### Example: 38 percent of 85

- **GIVEN** an account at 38% that is left at 85%
- **WHEN** its bar is drawn
- **THEN** 8 places are used, 9 are free, then comes the mark, and 2 places stay unused

##### Example: Past the mark, and without one

- **GIVEN** an account at 96% that is left at 85%, one at 1% that is left at 98%, and one at 40% that may be used up
- **WHEN** their bars are drawn
- **THEN** the first is used on both sides of the mark, the second has the mark at its last place, and the third has none

#### Scenario: What changes later

- **WHEN** the limit of an account rises before its reset
- **THEN** the text below it says when and to what

##### Example: Two steps and the reset

- **GIVEN** a in use with a limit of 85%, 95% on its last day, and nothing said for its last hour
- **WHEN** the queue is shown
- **THEN** the text below a has "95% from" and "used up from" with their times, and then its reset

##### Example: Nothing is known

- **GIVEN** an account that waits, with unknown usage and no known reset
- **WHEN** the queue is shown
- **THEN** there is no text below it

#### Scenario: An account comes back

- **WHEN** an account rests
- **THEN** its line says when it comes back and where

##### Example: The end of 5 hours

- **GIVEN** b as the second of three accounts, at the limit of its 5 hours
- **WHEN** the queue is shown
- **THEN** it rests with "5-hour limit", the end of that window, and "as 2nd"

##### Example: A limit that rises

- **GIVEN** b as the second, at 85% with a limit of 85% and 95% on its last day, and then the same at 88%
- **WHEN** the queue is shown
- **THEN** at 85% it is back with the last day "as 2nd" and "until 95%", and at 88%, of which too little is left then, after its weekly reset "at the end" and "until 85%"

##### Example: What is said and what happens

- **GIVEN** accounts with any usage, resets, limits and skips
- **WHEN** the queue is shown, and the clock goes to the time at which an account is said to be back at its place
- **THEN** the queue offers it then, and not a minute before

##### Example: No longer in cswap

- **GIVEN** an account that cswap does not list any more
- **WHEN** the queue is shown
- **THEN** it rests with that reason and without a time

#### Scenario: Long names

- **WHEN** a line does not fit into 80 characters
- **THEN** the names are shortened where they still tell the accounts apart

##### Example: Two of three are shortened

- **GIVEN** three accounts whose addresses have 40 characters, two of them with the same part before the `@`
- **WHEN** the queue is shown
- **THEN** those two have their whole address, and the third the part before the `@`

---
### Requirement: The skill shows the drawing

No executable check: this is guidance for Claude in `SKILL.md`; the tests check only that the text is there.

The `cswap-switch` skill SHALL tell Claude to show the drawing of the queue as it is, in a code block and in the language of the user, and SHALL tell it not to make a table of it.

#### Scenario: The user asks for the queue

- **WHEN** the user asks to see the queue
- **THEN** Claude shows the drawing, and not a table
