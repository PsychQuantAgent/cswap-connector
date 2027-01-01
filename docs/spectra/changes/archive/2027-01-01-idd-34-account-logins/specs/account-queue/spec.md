## MODIFIED Requirements

### Requirement: The queue is drawn as a line

The accounts SHALL be drawn below each other in three parts: the one in use, those that wait, in their order, and below a heading those that rest. An account rests when the queue does not offer it, except when only its usage is unknown: then it waits. One that needs a login rests, without a time (capability `account-login`). Each account that waits SHALL have its place in the list: `Next` for the one that is taken next, and otherwise a word such as `3rd`. `In use` stands for the first place and `Next` for the second; when an account has another place, it SHALL be added, as in `In use (2nd)`. An arrow SHALL lead from each account to the one that waits after it. An account that rests and keeps its place SHALL have the place that it has now.

The account in use and those that wait SHALL have a bar of 20 places for the week: what is used, what may still be used, a mark where the account is left, and what stays unused behind it. Beside it SHALL stand the percentage that is used and the one at which the account is left, or that it may be used up. The queue does not leave the target of a `switch-at`, or the only other account of a queue that goes round once; such an account SHALL have a mark and a second percentage only for a limit of its own. One text below the account SHALL say what changes later: when its limit rises, whether its limit is only for this week, its weekly reset, and a 5-hour window that is at 95% or more. When nothing of this is known, there SHALL be no such text.

An account that rests SHALL have the reason, when it comes back, as far as this is known, and whether at the end or at its place. When its 5-hour window is the reason or gives the time, it SHALL say so. The time SHALL follow from the same rule that offers an account, also for a 5-hour window that lasts longer than the week. An account comes back at the end after its weekly reset, and at its place when its 5-hour window ends, its limit rises, or a skip ends of which the weekly reset is not known any more. No number SHALL be said for a place in the future, because the accounts before it can go to the end until then. When an account comes back at another time than its weekly reset, that reset SHALL be shown too.

When a line would be longer than 80 characters, an account SHALL be shown by the part of its address before the `@`, if no other account of cswap has the same part no command takes it for another one, and it does not begin with a digit, as a number or a place does. In a queue that has ended no account rests, none is next, and there is no arrow and no percentage at which an account is left. The JSON SHALL NOT change with the drawing.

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

##### Example: Nobody leaves it

- **GIVEN** a switch in advance from a to b at 70%, and then a queue of a and c that goes round once
- **WHEN** each is shown
- **THEN** b has no second percentage in the first, and c has none in the second; with a limit of 60% for b, it has "until 60%"

##### Example: Left while another one rests

- **GIVEN** a queue of a, b and c that goes round once, and b at the limit of its 5 hours
- **WHEN** the queue is shown
- **THEN** c has "until 98%", because b can come after it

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
- **THEN** it rests with `2nd` in front, "5-hour limit", the end of that window, "at its place", and its weekly reset

##### Example: A limit that rises

- **GIVEN** b as the second, at 85% with a limit of 85% and 95% on its last day, and then the same at 88%
- **WHEN** the queue is shown
- **THEN** at 85% it is back with the last day "at its place" and "until 95%", and at 88%, of which too little is left then, after its weekly reset "at the end" and "until 85%"

##### Example: What is said and what happens

- **GIVEN** accounts with any usage, resets, limits and skips
- **WHEN** the queue is shown, and the clock goes to the time at which an account is said to be back
- **THEN** the queue offers it then, and not a minute before; and one that is said to be back at the end is offered with its new week at that time

##### Example: No longer in cswap

- **GIVEN** an account that cswap does not list any more
- **WHEN** the queue is shown
- **THEN** it rests with that reason and without a time

##### Example: 5 hours that last longer than the week

- **GIVEN** b with its week used up until 11:00 and its 5 hours used up until 13:00
- **WHEN** the queue is shown
- **THEN** b is back at 13:00 "at the end", and its line names the 5 hours

##### Example: A skip without a known reset

- **GIVEN** b skipped until its weekly reset, and a cswap that does not say any more when that is
- **WHEN** the queue is shown
- **THEN** b is back at the end of the skip, at its place

#### Scenario: Long names

- **WHEN** a line does not fit into 80 characters
- **THEN** the names are shortened where they still tell the accounts apart

##### Example: Two of three are shortened

- **GIVEN** three accounts whose addresses have 40 characters, two of them with the same part before the `@`
- **WHEN** the queue is shown
- **THEN** those two have their whole address, and the third the part before the `@`

##### Example: The alias of another account

- **GIVEN** an account `work@…` with an address of 41 characters, and another one with the alias `work`
- **WHEN** the queue is shown
- **THEN** the first one has its whole address
