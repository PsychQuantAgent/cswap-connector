# account-reminders Specification

## Purpose

What the user is told about the use of an account, and when. A reminder is a tag on one account. It tells something and changes nothing.

## Requirements

### Requirement: An account can have a reminder

The user SHALL be able to give an account a reminder: at one or more percentages of its week, from 1% to 99.9%, before its quota expires, or both. It SHALL belong to the account and not to the queue, as a limit does (capability `account-limits`): it stays when the queue ends, and can be set without a queue. A new reminder SHALL replace the old one. `queue show` and `cswap_queue` SHALL show which account has which reminder, and that there is none otherwise. `undo` SHALL take it back like a limit. Setting or removing one SHALL need no dialog, because nothing is switched by it.

#### Scenario: A reminder is set

- **WHEN** the user gives an account a reminder
- **THEN** it is shown with the queue, and no switch changes

##### Example: At two percentages

- **GIVEN** a queue of a and b
- **WHEN** `queue remind a 90 80` runs, and the queue is shown as text and as JSON
- **THEN** both name 80% and 90% for a, and the limit of a is the same as before

##### Example: Replaced, removed and taken back

- **GIVEN** a with a reminder at 80%
- **WHEN** it gets one at 70%, then `--none`, and then `undo` runs
- **THEN** it has 70%, then none, and then 70%

##### Example: Without a queue

- **GIVEN** no queue
- **WHEN** a gets a reminder at 80%, and then a queue of a and b is set
- **THEN** the queue has the reminder

#### Scenario: A reminder that is not possible

- **WHEN** a percentage is below 1 or above 99.9, or nothing says when to remind
- **THEN** it is refused with one sentence, and nothing is stored

##### Example: Refused reminders

- **GIVEN** a queue
- **WHEN** 0, 100, no percentage, and `--none` with a percentage are given
- **THEN** each is refused, and no account has a reminder

---
### Requirement: A reminder tells once and changes nothing

While the account is in use, a reminder SHALL come at a break when its week has reached one of the percentages. With a reminder before its quota expires, it SHALL come while another account is in use that resets later, this one can be offered, and 2 days, 1 day or 12 hours are left until its weekly reset. It SHALL come only while a queue runs that has this account. Each of these points SHALL be told once on the whole Mac for each week. Points that have passed between two breaks SHALL be told in one line. What has passed already when the reminder is set or brought back, or when the account comes into the queue, SHALL NOT be told. A percentage that is reached together with the limit SHALL NOT be told either; in the last hour before the weekly reset, an account without a limit for that hour has none that counts here. Usage that is unknown while a reminder is changed SHALL NOT make a percentage come again. Usage that is not known SHALL NOT be a reason for a line. A percentage at or above the limit that holds now SHALL NOT be told, because the account has been left by then. The line SHALL name the account, what was used, its reset, and at which limit the queue switches to which account, or why no other one is offered. It SHALL NOT ask anything. The switch SHALL come at the limit, with a reminder and without one. When the queue has switched away from an account, the points before its reset that have passed SHALL count as told.

#### Scenario: A percentage is reached

- **WHEN** the account in use reaches a percentage of its reminder
- **THEN** one line comes at the next break

##### Example: At 80 and 90

- **GIVEN** a in use with a reminder at 80% and 90%, and b
- **WHEN** a is at 79%, 81%, 85%, 91% and 97% in five breaks
- **THEN** lines come at 81% and at 91%, both say that the queue switches to b at 98%, and nothing is switched

##### Example: Once a week, whatever happens to the queue

- **GIVEN** a at 85% with a reminder at 80%, b with one before its reset in 20 hours, and both told
- **WHEN** the queue is stopped and set again, in another case b is removed and added, in another one the reminder of b is removed and `undo` runs, and in another one the reminder was there before the queue
- **THEN** nothing is told again

##### Example: Two points between two breaks

- **GIVEN** the same with a at 79%
- **WHEN** a is at 92% at the next break, and stays there
- **THEN** one line comes

##### Example: Above the limit

- **GIVEN** a with a limit of 85% and a reminder at 80% and 90%
- **WHEN** a is at 84%, and no other account is offered, and later at 91%
- **THEN** the line of the reminder comes once, and the one about the limit once

##### Example: Set late

- **GIVEN** a at 85%
- **WHEN** a gets a reminder at 80% and 90%, and breaks come at 85% and at 90%
- **THEN** one line comes, at 90%

#### Scenario: Quota expires

- **WHEN** an account with a reminder before its reset is not in use, and its week ends before that of the account in use
- **THEN** one line comes at each of the three points

##### Example: Two days, one day, twelve hours

- **GIVEN** a that resets in 5 days, and b at 40% that resets in 50 hours and has a reminder before its reset
- **WHEN** breaks come 50, 47, 30, 23 and 11 hours before the reset of b
- **THEN** lines come at 47, 23 and 11 hours, and a stays in use

##### Example: The account that was just left

- **GIVEN** a with a reminder before its reset in 40 hours, and b that resets in 5 days
- **WHEN** the queue has switched from a to b, and breaks come one minute later and 23 hours before the reset of a
- **THEN** the first tells nothing about a, and the second does

##### Example: Left, and then switched on by hand

- **GIVEN** a with a reminder before its reset in 20 hours, `queue switch b` that cswap reported as done, and a list that could not be read after it
- **WHEN** the user switches to c by hand, the queue is resumed, and a break comes
- **THEN** nothing is told about a


<!-- @trace
source: idd-49-fix1
updated: 2027-01-02
code:
  - CHANGELOG.md
  - Tests/CswapCoreTests/QueueStepTests.swift
  - Sources/CswapCore/QueueReasons.swift
  - Sources/CswapCore/QueueLook.swift
  - plugins/cswap-connector/CLAUDE.md
  - Sources/CswapCore/QueueAskHook.swift
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
  - Sources/CswapCore/QueueChange.swift
  - Tests/CswapCoreTests/AccountLimitTests.swift
  - Tests/CswapCoreTests/QueueChangeTests.swift
  - Sources/CswapCore/QueueText.swift
  - README.md
-->

---
### Requirement: Without a reminder nothing is said about the use

For an account without a reminder, the user SHALL NOT be told how much of it was used or that its quota expires. What needs the user SHALL be told all the same, and there are only these five cases: an account has to be signed in again or its login ends soon (capability `account-login`), the queue has paused, the account in use has reached its weekly limit, one below 100%, and no other one is offered (capability `account-limits`), the switch of the queue at the limit has failed more than once (told once until a switch has worked, with the error), and the resets have changed so that the queue proposes a new order.

#### Scenario: Up to the limit in silence

- **WHEN** an account without a reminder is used up to its limit
- **THEN** no line comes, and the queue switches

##### Example: From 10 to 98 percent

- **GIVEN** a and b without a reminder, where b resets in 11 hours and a in 4 days
- **WHEN** a is at 10%, 80%, 95% and 97.9% in four breaks, and then a background look comes at 98%
- **THEN** no line comes, and b is in use

##### Example: Told all the same

- **GIVEN** no reminder
- **WHEN** b needs a login, in another case the user switches by hand, in another one a is at its limit and no other account is offered, and in another one b resets early
- **THEN** each of them gives one line

#### Scenario: The switch keeps failing

- **WHEN** the switch at the limit fails more than once
- **THEN** one line names both accounts and the error, and the queue tries again

##### Example: Told after the second failure

- **GIVEN** a at its limit, b, and a cswap whose switch fails with "Keychain locked"
- **WHEN** breaks come after the first failure, after several, and for an hour after that
- **THEN** nothing comes after the first, one line comes then, and no other one


<!-- @trace
source: idd-49-fix1
updated: 2027-01-02
code:
  - CHANGELOG.md
  - Tests/CswapCoreTests/QueueStepTests.swift
  - Sources/CswapCore/QueueReasons.swift
  - Sources/CswapCore/QueueLook.swift
  - plugins/cswap-connector/CLAUDE.md
  - Sources/CswapCore/QueueAskHook.swift
  - plugins/cswap-connector/skills/cswap-switch/SKILL.md
  - Sources/CswapCore/QueueChange.swift
  - Tests/CswapCoreTests/AccountLimitTests.swift
  - Tests/CswapCoreTests/QueueChangeTests.swift
  - Sources/CswapCore/QueueText.swift
  - README.md
-->

---
### Requirement: The skill keeps quiet within the range of the user

No executable check: this is guidance for Claude in `SKILL.md`; the tests check only that the text is there.

The `cswap-switch` skill SHALL tell Claude the three words *switch queue*, *limit* and *reminder* and what they mean. Within the limits that the user has set, Claude SHALL NOT tell them the percentage of an account unasked, SHALL NOT ask whether to switch earlier, and SHALL NOT set a reminder that they did not ask for.

#### Scenario: The account in use is at 90 percent

- **WHEN** the account in use is at 90%, its limit is 98%, and it has no reminder
- **THEN** Claude says nothing about it and goes on with its work
