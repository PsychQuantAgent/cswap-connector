# account-queue Specification

## Purpose

A queue of accounts that goes round: which account comes next, when the queue switches, what the user is told, and how a switch is carried out.

### Words used here

- **switch queue**, or queue: accounts that are used in turn. At the limit of the account in use it switches to the next one by itself.
- **limit**: the percentage of its week at which an account is left: its own (capability `account-limits`), or the default limit, 98% unless the user has set another one. For the 5-hour window the default limit holds.
- **reminder**: a tag on one account that tells the user something and changes nothing (capability `account-reminders`).
- **used**: the percentage of a window that `cswap list` reports as current. A percentage that cswap marks as old, or that is from before a reset, is unknown.
- **offered account**: an account that the queue may name by itself. Its usage is known, at least 10% of its 7-day quota is left for at least 1 more hour, and both windows are below 99% and below the limit. An account at its 5-hour limit is offered again when that window has reset.
- **next account**: the first account in the list that is not in use and is an offered account.
- **break**: the end of an answer in a session that has no background task and no scheduled task.
- **look**: one read of cswap that brings the stored queue up to date.

## Requirements

### Requirement: The order follows the resets

The queue SHALL be a list of accounts that the user agreed to. When the 7-day window of an account resets, the account SHALL move to the end. When resets were missed, the last one of each account SHALL count. A window has reset only when the expected time has passed; a later time before that is one that differs from the expected one. Resets less than 1 hour apart SHALL count as the same. An account that is full (99%), or at the percentage at which the queue leaves an account, in either of its windows SHALL NOT be offered, because it would be left again at once. What is shown as the next account SHALL be the one that is offered and taken. An account that is not offered SHALL keep its place. When a reset time differs by more than 1 hour from the expected one and sorting by reset gives another order, the queue SHALL propose the new order and keep the present one until the user sets another one.

#### Scenario: A full account

- **WHEN** b@example.com is before c@example.com in the list and is full
- **THEN** the next account is c@example.com, and b@example.com keeps its place

##### Example: The full account is passed over

- **GIVEN** the list a (in use), b at 99%, c at 20%
- **WHEN** the queue looks
- **THEN** the next account is c, and the list is a, b, c

#### Scenario: An account at its 5-hour limit

- **WHEN** the 5-hour window of an unused account is at 99% or more
- **THEN** the account is passed over, and offered again when that window has reset

##### Example: Passed over until the reset

- **GIVEN** the list a (in use), b with 100% of its 5 hours, which reset in 30 minutes, and c
- **WHEN** the queue looks now and again after 31 minutes
- **THEN** the next account is c at first, and then b

##### Example: A window that has not begun

- **GIVEN** cswap reports 0% and no reset time for the 5-hour window of b
- **WHEN** the queue looks
- **THEN** b is offered

#### Scenario: A weekly reset

- **WHEN** the 7-day window of an account resets
- **THEN** the account moves to the end of the list, and nothing is told

##### Example: The account that reset goes to the end

- **GIVEN** the list a, b, c, where b resets on Wednesday
- **WHEN** the queue looks on Thursday and cswap reports the reset of b one week later
- **THEN** the list is a, c, b

##### Example: Missed for more than a week

- **GIVEN** the list a, b, c, which reset in 4, 5 and 6 days, and then every week
- **WHEN** the queue looks again after 11.5 days
- **THEN** the list is b, c, a, because the last reset of a is the latest one

#### Scenario: An extra reset

- **WHEN** windows reset early and at new times that give another order
- **THEN** the user is told the new order, and the order stays until the user sets another one

##### Example: The new order is only proposed

- **GIVEN** the list a, b, c in the order of their resets
- **WHEN** cswap reports that c now resets first
- **THEN** the list stays a, b, c, and the line for the user names the order c, a, b

##### Example: A week later before the old time has passed

- **GIVEN** the list a, b, c, and a that resets in 4 days
- **WHEN** cswap reports that a now resets in 11 days
- **THEN** the list stays a, b, c, and the line for the user names the order b, c, a

#### Scenario: An account that would be left again

- **WHEN** an account that is not in use is at the default limit in one of its windows
- **THEN** it is passed over like a full one, and what is shown says why

##### Example: At 98 percent of its 5 hours

- **GIVEN** b at 98% of its 5 hours, which reset in 2 hours, and c
- **WHEN** the queue looks, and again with b at 97%
- **THEN** the next account is c at first, and then b

##### Example: Left at 60 percent

- **GIVEN** a queue with a default limit of 60%, a at 60%, b at 65% and c at 20%
- **WHEN** the queue is shown and a background look runs
- **THEN** the next account is c in both, and with 100% in place of 60% it is b

---
### Requirement: An ordinary end of an answer costs almost nothing

Without a queue, or before the next look is due, the `Stop` hook SHALL start no program. The hooks of all sessions together SHALL read cswap at most once in the time that fits the distance ("The time to the next look follows the distance"), also when a line is due, and at most once in 10 minutes while cswap fails, also when a background look runs in between. A reminder that is due is told from the usage that is stored, as long as that is at most 10 minutes old. There is one exception: when it is not known whether a switch worked, the next look SHALL be due at once, once for each switch.

#### Scenario: Nothing is due

- **WHEN** a session ends its answer without a queue, or before the next look is due
- **THEN** the wrapper ends after a few file tests

##### Example: No program on the path

- **GIVEN** a `PATH` without any program
- **WHEN** the wrapper runs `queue-ask` without `next-look`, and with one in the future
- **THEN** it exits 0 both times without starting the plugin's program

##### Example: A reminder that another read made due

- **GIVEN** a reminder for a at 80%, `queue show` has just read that a is at 81%, and cswap does not answer any more
- **WHEN** the hook runs at a break
- **THEN** it tells it, and cswap is not read

#### Scenario: cswap fails while a reminder is due

- **WHEN** cswap cannot be read, and the stored usage would be a reason for a reminder
- **THEN** the hooks still wait 10 minutes between two reads

##### Example: Half an hour of breaks

- **GIVEN** a queue with a at 81%, a reminder for a at 80%, and a cswap that does not answer
- **WHEN** there is a break and a background look every 2 minutes for 30 minutes
- **THEN** the breaks read cswap 3 times at most

#### Scenario: A switch has an open result

- **WHEN** `queue switch` ends and it is not known whether the switch worked
- **THEN** the next break reads cswap, although the last look was a moment ago

##### Example: Due at once

- **GIVEN** `cswap switch b` worked, and cswap could not be read after it
- **WHEN** two breaks follow in the same minute
- **THEN** the first one reads cswap and the queue says that b is in use, and the second one reads nothing

---
### Requirement: Frequent switching is prevented

The program SHALL refuse a switch within 3 minutes of the last one. The time counts from the moment at which cswap reported the switch, or, without such a report, at which the new account was seen in use. A switch of which it is not known whether it worked SHALL count from its start. Each of them SHALL have a line of its own in the history, which a later attempt neither replaces nor removes. After the third switch within 1 hour, the queue SHALL pause and tell the user, and say how often cswap was told to switch. When nobody knows the result of the third one, it SHALL do so 2 minutes after its start, also when the account from before is in use. When the third one is a switch of `switch-at` and the user has gone back before the queue looked, the queue SHALL pause at that look. `queue resume` SHALL NOT forget these switches: until the hour is over, the queue pauses again after each further one. Both SHALL also count the switches that an earlier queue or a `switch-at` made, also after `queue stop`, because they are what gets accounts flagged.

#### Scenario: Shortly after a switch

- **WHEN** `queue switch` is run within 3 minutes of the last switch
- **THEN** nothing is switched, and the output says when it is possible

##### Example: Two minutes later

- **GIVEN** a switch was made at 08:00
- **WHEN** `queue switch` runs at 08:02
- **THEN** it is refused and names 08:03

##### Example: A slow switch

- **GIVEN** `cswap switch b` took 100 seconds
- **WHEN** `queue switch c` runs 2 minutes after it ended
- **THEN** it is refused

##### Example: It is not known whether the last one worked

- **GIVEN** `cswap switch b` did not end in time, and a is still in use
- **WHEN** `queue switch c` runs 2 and 3 minutes after it was started
- **THEN** the first is refused, and the second is made

##### Example: Switched by hand before anyone looked

- **GIVEN** `cswap switch b` did not end in time, and the user has switched to c since
- **WHEN** the queue looks 2 minutes later, is resumed, and `queue switch a` runs at once and again 3 minutes later
- **THEN** the history has the switch to b, the first is refused, and the second is made

##### Example: The switch of `switch-at`

- **GIVEN** `switch-at` in a terminal has just switched from a to b, and the queue was resumed after it
- **WHEN** `queue switch c` runs one minute after that switch
- **THEN** it is refused

#### Scenario: Many switches

- **WHEN** the third switch within 1 hour was made
- **THEN** the queue is paused, says why, and switches nothing more until the user resumes it

##### Example: The third within an hour

- **GIVEN** switches at 08:00 and 08:20
- **WHEN** a third one is made at 08:40
- **THEN** it is carried out and the queue is paused

##### Example: The first one was seen late

- **GIVEN** `queue switch b` that worked, a list that could not be read after it, and the next break 11 minutes later
- **WHEN** `queue switch c` and `queue switch a` run at that time and 4 minutes later
- **THEN** both are made, and after the second the queue is paused, because it was the third switch within an hour

##### Example: One of `switch-at` that was taken back

- **GIVEN** two switches of the queue, to b and to c, then one of `switch-at` from c to a, and a user who goes back to c at once
- **WHEN** `queue switch a` runs 10 minutes later, and again after `resume` and a look
- **THEN** the first is refused because the queue has paused after 3 switches within an hour, and the second is made

#### Scenario: Another queue

- **WHEN** a queue is stopped or has ended, and another one is set or registered
- **THEN** the switches of the last hour still count

##### Example: Stopped and set again

- **GIVEN** switches at 08:00 and 08:20, and a queue that was stopped and set again at 08:21
- **WHEN** `queue switch` runs at 08:22 and at 08:24
- **THEN** the first is refused, and after the second the queue is paused

#### Scenario: An attempt whose result nobody knows

- **WHEN** it is not known whether a switch worked
- **THEN** it counts, whatever comes after it

##### Example: The next one fails

- **GIVEN** `queue switch b` that did not end in time, with a still in use
- **WHEN** it is run again 5 minutes later and fails for certain
- **THEN** the history has the first attempt with an unknown result, and nothing of the second

##### Example: Stopped three times

- **GIVEN** a program that is stopped right after `cswap switch`, three times within an hour, and a user who switches back by hand each time
- **WHEN** the queue looks after the third time
- **THEN** it is paused, because this was the third switch within an hour

---
### Requirement: A switch by hand pauses the queue

When cswap reports another account in use than the queue holds, the queue SHALL pause and say so, and SHALL NOT switch back. When cswap reports none, nothing SHALL change. A switch of the queue explains that its target is in use. What it explains depends on what is known about it, and there are only these three cases:

- cswap reported success, or the program has seen the target in use after its own switch: the change is that switch, however much time has passed.
- Nobody knows the result, because the program was stopped or cswap did not answer: the change counts as that switch for 10 minutes from its start. After that the queue SHALL pause, and the text SHALL say that nobody has seen the result. It SHALL NOT say that someone switched by hand, because that is not known either. The history SHALL keep the switch as one of unknown result, and it counts from its start. When a look more than 10 minutes after its start has seen the account from before in use, a change after that is one by hand. So is one after a look that has already seen another account in use since its start.
- The switch has certainly failed: a change after it is one by hand.

When an earlier queue made the last switch in the history, a change to its target SHALL pause the new queue, also within the 10 minutes. The text SHALL say that the queue made this switch, or, when nobody knows its result, that nobody has seen that.

When it is known that a switch worked, and cswap then has another account in use, the user has switched by hand after it. The queue SHALL pause and SHALL name the target of the switch as the account that was left, and the switch SHALL explain nothing any more. The registered switch of `switch-at`, and `switch-at` in a terminal, SHALL use the same rule. When the list right after `cswap switch` has another account than the target in use, the switch has failed, whatever cswap reported. When the account in use is not in the queue, the queue SHALL pause, and nothing SHALL be switched by itself.

A `switch-at` in a terminal can switch while the queue runs. The queue SHALL pause then too, but the text SHALL name `switch-at` and SHALL NOT say that someone switched by hand. It is the reason only when the last switch in the history is one of `switch-at` from the account that the queue holds to the one in use now, and is not older than the time since which the queue has held that account. A registered switch of `switch-at` is not such a queue: it ends and says which account is active, or names `switch-at` when its own switch had worked before. When nobody knows the result of that switch, the 10 minutes above SHALL count for it in the same way. `switch-at` reads the accounts right before its switch, so when that has worked, it is the reason also when the queue has an earlier attempt to the same account with an unknown result. When it has worked, and the queue still held the account from before at a look more than 2 minutes after that, someone has gone back, and a change after that is one by hand.

#### Scenario: Switched by hand

- **WHEN** the user switches with cswap
- **THEN** the queue is paused, and the next break shows one line that says so

##### Example: Paused and told once

- **GIVEN** a is in use and the user switches to c by hand
- **WHEN** two breaks follow
- **THEN** the first one says that the queue is paused and why, the second one nothing

#### Scenario: After a restart

- **WHEN** the Mac restarts and cswap names the account that the file holds
- **THEN** the queue goes on with its order, the reminders that were told and the time of its last switch

##### Example: Everything is in the file

- **GIVEN** a queue that has told a reminder at 80%
- **WHEN** another process reads the file and looks again
- **THEN** it tells nothing

#### Scenario: A switch that failed

- **WHEN** cswap reported that a switch failed, and later its target is in use
- **THEN** someone switched by hand, and the queue is paused

##### Example: Switched by hand afterwards

- **GIVEN** `queue switch b` failed, and a is still in use
- **WHEN** the user switches to b with cswap and the queue looks
- **THEN** the queue is paused, and the history has no switch to b

#### Scenario: The account in use is not in the queue

- **WHEN** a switch takes effect after its target was removed from the queue
- **THEN** the switch is in the history, and the queue is paused

##### Example: Its target was removed meanwhile

- **GIVEN** a running queue, a switch to b of which it is not known whether it worked, and b that was then removed
- **WHEN** the next look sees b in use, at 99%
- **THEN** the queue is paused because b is not in the queue, and no other switch follows

#### Scenario: A started switch without a result

- **WHEN** the program was stopped after it had stored the start of a switch
- **THEN** a change to its target counts as that switch for 10 minutes only

##### Example: A day later

- **GIVEN** the stored queue says that a switch from a to b was started, and nothing more
- **WHEN** the user switches to b by hand a day later
- **THEN** the queue is paused because b is in use after a switch to b of which nobody has seen the result, the history has that switch as one of unknown result, and nobody is told that the queue switched

##### Example: A new queue after it

- **GIVEN** `queue switch b` of which nobody knows the result, and a queue that is stopped after it, and then set again or brought back with `queue undo`
- **WHEN** b is in use 3 minutes, an hour or a day later
- **THEN** the new queue is paused because b is in use after a switch to b of which nobody has seen the result, and nobody is told that the queue switched

##### Example: Reported, and then the queue was stopped

- **GIVEN** `queue switch b` that cswap reported as done, a list that cannot be read after it, and `queue stop`
- **WHEN** `queue undo` brings the queue back a minute later
- **THEN** it is paused because b is in use after a switch to it that the queue made

##### Example: Seen once

- **GIVEN** a switch from a to b of which nobody knows the result, made by `switch-at` or by a queue before this one
- **WHEN** looks see b after 1 minute, a after 2 and b after 3, and the queue is resumed after each
- **THEN** only the first pause names that switch, and the other two say that the account was changed by hand

##### Example: No active account in between

- **GIVEN** `queue switch b` of which nobody knows the result
- **WHEN** looks see a after 5 minutes, no active account after 12, and b after 14
- **THEN** the pause says that nobody has seen the result

##### Example: A look in between

- **GIVEN** `queue switch b` of which nobody knows the result
- **WHEN** a look sees a after 5 minutes, in another case after 11, and b is in use after 20 minutes
- **THEN** the first pause says that nobody has seen the result, and the second that the account was changed by hand

#### Scenario: The result is seen late

- **WHEN** a switch worked and cswap reported it, and the program sees the new account only after some time
- **THEN** it is the switch that the queue made: the queue goes on, with one line in the history and one notice

##### Example: No break for a while

- **GIVEN** `queue switch b` that worked, and a list that could not be read after it
- **WHEN** the next look comes 11 minutes, an hour or a day later
- **THEN** the queue goes on with b, and the history has the time at which cswap reported it

##### Example: Two slow reads in a row

- **GIVEN** the same switch, and a next break at which cswap does not answer either
- **WHEN** the break 10 minutes after that one reads cswap
- **THEN** the queue goes on with b

##### Example: The Mac sleeps during the switch

- **GIVEN** a Mac that sleeps for 12 minutes, or for 8 hours, while `cswap switch b` runs, and a cswap that reports success, or that is stopped at its time limit
- **WHEN** the program then sees b in use
- **THEN** the queue goes on with b, and `queue switch c` is refused 10 seconds later

#### Scenario: Someone goes back by hand after a switch

- **WHEN** a switch worked, and a look sees that another account is in use
- **THEN** the queue is paused, and the switch explains nothing any more

##### Example: Stopped after the history

- **GIVEN** a running queue, and a program that was stopped after it had written that its switch from a to b worked
- **WHEN** the user switches back to a, a look follows, and 5 hours later the user switches to b
- **THEN** the first look pauses the queue because the account was changed by hand, from b to a, and nothing is switched or told after that

##### Example: A third account

- **GIVEN** `queue switch b` that worked, and a list that could not be read after it
- **WHEN** the user switches to c before the next look
- **THEN** the queue is paused because the account was changed by hand, from b to c, and the history says that the switch to b worked

#### Scenario: `switch-at` in a terminal while the queue runs

- **WHEN** `switch-at` has switched the account that the queue holds
- **THEN** the queue pauses and says what has switched

##### Example: It is named

- **GIVEN** a queue with a in use, and `switch-at --at 99` from a to b in a terminal
- **WHEN** it has switched at 99%, and the queue looks at the next break
- **THEN** the queue is paused because `switch-at` changed the account in use, from a to b

##### Example: A queue that goes round once

- **GIVEN** the same with a queue that goes round once
- **WHEN** it looks after the switch
- **THEN** it has ended for the same reason

##### Example: A change by hand after it

- **GIVEN** the same, and a queue that the user resumes after each pause
- **WHEN** the user goes back to a, and later to b again
- **THEN** both pauses say that the account was changed by hand

##### Example: After an attempt of the queue

- **GIVEN** a switch of the queue from a to b of which nobody knows the result, and one of `switch-at` from a to b 4 minutes later that worked
- **WHEN** the queue looks 1 minute after that
- **THEN** it pauses and names `switch-at`, and the history keeps its own switch as one of unknown result

##### Example: Gone back before the queue looked

- **GIVEN** a switch of `switch-at` from a to b that worked, and a user who goes back to a before the queue looks
- **WHEN** the queue sees a 5 minutes after the switch, and b in use 5 minutes later
- **THEN** the pause says that the account was changed by hand

##### Example: Nobody knows the result

- **GIVEN** a switch of `switch-at` from a to b of which nobody knows the result
- **WHEN** the queue sees b in use 9 minutes after its start, 11 minutes after it, also when it has seen a after 3 minutes, and 14 minutes after it when it has seen a after 12 minutes
- **THEN** the first text names `switch-at`, the second says that nobody has seen the result, and the third says that the account was changed by hand

---
### Requirement: The user changes the queue at any time

`queue` SHALL set the order, add, remove and move an account, set limits, the default limit and reminders, pause, resume and stop, and SHALL print the queue before and after. `--dry-run` SHALL print the same and store nothing of the queue; the usage that it reads can be recorded for the estimate. Setting an order for a queue that exists SHALL keep the limits, the reminders and which of them were told. `queue rules` and its options of earlier versions SHALL be refused with what takes their place. When the user moves, adds or removes an account, a proposed order SHALL end, because they have seen and changed the order. When cswap cannot be read, `set`, `add` and `resume` SHALL try once more, and then say that the same yes can be given again. An account that is added without a place SHALL go to the place that its reset gives. There SHALL be one queue at a time. A queue SHALL have at least two accounts; removing one of two SHALL be refused, and the output names `queue stop`. `queue stop` SHALL say that the queue is stopped only when its file is gone. A queue set with `--once` SHALL drop an account when it is left, SHALL end at its last account, and SHALL end where another queue would pause by itself. `queue pause` SHALL pause it like any other, and `queue resume` goes on.

#### Scenario: One account is added

- **WHEN** the user adds an account without naming a place
- **THEN** it goes before the first account that resets later

##### Example: Placed by its reset

- **GIVEN** the list a (Friday), c (Sunday)
- **WHEN** b, which resets on Saturday, is added
- **THEN** the list is a, b, c

#### Scenario: Two accounts reset together

- **WHEN** the user sets a queue with two accounts that reset within 1 hour of each other
- **THEN** the output names both, so that the user says which one is first

##### Example: Both are named

- **GIVEN** b and c reset 20 minutes apart
- **WHEN** a queue of a, b and c is set
- **THEN** the output says that b and c reset at about the same time

#### Scenario: The new order after an extra reset

- **WHEN** the user agrees to the order that the queue proposed
- **THEN** setting that order ends the proposal

##### Example: The proposed order is set

- **GIVEN** the queue proposed the order c, a, b
- **WHEN** `queue set c a b` runs
- **THEN** the list is c, a, b, and no order is proposed any more

#### Scenario: A dry run

- **WHEN** a change is made with `--dry-run`
- **THEN** the output shows both states and nothing is stored

##### Example: Nothing is written

- **GIVEN** no queue
- **WHEN** `queue set a b --dry-run` runs
- **THEN** the output shows the queue, and the folder `.cswap` does not exist

#### Scenario: Once

- **WHEN** a queue that goes round once takes its last account
- **THEN** it ends, and the next session start reports it

##### Example: Two accounts, one switch

- **GIVEN** a queue of a and b set with `--once`
- **WHEN** b is taken
- **THEN** the queue has ended and a report waits for the next session

#### Scenario: Stopped

- **WHEN** `queue stop` runs
- **THEN** the queue is gone, or the output says that nothing was changed

##### Example: The file cannot be removed

- **GIVEN** a folder `.cswap` that cannot be written
- **WHEN** `queue stop` runs
- **THEN** it exits 9, says that nothing was changed, and the queue still runs

#### Scenario: The order is changed another way

- **WHEN** an order is proposed, and the user moves, adds or removes an account
- **THEN** the proposal ends

##### Example: Moved, added or removed

- **GIVEN** the queue proposed the order c, a, b
- **WHEN** `queue move c 1`, `queue remove b` or `queue add` of a fourth account runs
- **THEN** no order is proposed any more

#### Scenario: The first read of a change fails

- **WHEN** `queue set`, `queue add` or `queue resume` cannot read cswap at the first try
- **THEN** it tries once more before it gives up

##### Example: One slow answer to a change

- **GIVEN** a cswap that does not answer in time once, and in another case twice
- **WHEN** `queue set a b` runs
- **THEN** the first sets the queue, and the second changes nothing and says that the same yes can be given again

---
### Requirement: Showing the queue is always possible

`queue show` SHALL draw the accounts as a line (see "The queue is drawn as a line"), each with its number in cswap unless its shown name has it already, which one is in use, what is used, the reset in local time, the next account, whether the queue is paused and why, the default limit, the reminders and the last switches. It SHALL say when the usage was read. Usage that is stored and at most 5 minutes old SHALL be shown without reading cswap. Older usage SHALL be read again once, and so SHALL newer usage while it is not known whether a switch worked. When that fails, the stored usage SHALL be shown with its time and the reason, and the exit code SHALL still be 0. When a queue runs and has lost its LaunchAgent, it SHALL say that; for a paused queue the pause is the reason. Without a queue, it SHALL say so and how to set one.

#### Scenario: cswap does not answer

- **WHEN** cswap cannot be read
- **THEN** the order, the limits and the last known usage are shown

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

- **WHEN** a queue that runs has no LaunchAgent
- **THEN** a running one says so, and a paused one does not

##### Example: Paused and resumed

- **GIVEN** a paused queue without its LaunchAgent
- **WHEN** it is shown, resumed, and shown again after the LaunchAgent was lost once more
- **THEN** only the second answer names the LaunchAgent

---
### Requirement: One file holds the queue

The queue SHALL be stored in `.cswap/queue.json` in the Claude config folder, which `CLAUDE_CONFIG_DIR` moves. The folder SHALL be created with the first queue. Only the user of the Mac SHALL be able to read it. This protects against other users of the Mac and against broken files. Programs that run as the same user are trusted; nothing here protects against them. Writing SHALL be atomic and guarded by a lock.

#### Scenario: Several processes at once

- **WHEN** several processes change the queue at the same moment
- **THEN** no change is lost and the file is always whole

##### Example: Eight changes at once

- **GIVEN** a queue
- **WHEN** eight threads each add one line to it
- **THEN** all eight are in the file

#### Scenario: Who can read it

- **WHEN** the first queue is set
- **THEN** the folder has the mode 0700 and the files have the mode 0600

##### Example: The modes

- **GIVEN** no folder `.cswap`
- **WHEN** a queue is stored
- **THEN** the folder has the mode 0700, and `queue.json` has the mode 0600

---
### Requirement: A file that cannot be read stops the queue

A `queue.json` that cannot be read, that has values which no change can set, or that a newer version wrote, SHALL NOT be changed and SHALL NOT lead to a switch. The user SHALL be told once at a break. Without `next-look` the wrapper starts no program, so then only the start of a session tells it; that can be more than once. `queue stop` SHALL set the file aside under another name.

#### Scenario: A broken file

- **WHEN** the file is cut off and several sessions reach a break
- **THEN** one of them shows the message, and the file stays as it is

##### Example: Told once

- **GIVEN** a `queue.json` that is cut off
- **WHEN** three breaks follow
- **THEN** the first one shows the message, and the content of the file is the same

##### Example: Values that no change can set

- **GIVEN** a `queue.json` that leaves at 0%, looks every 0 seconds, or has an account twice
- **WHEN** it is read
- **THEN** it counts as damaged

---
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

---
### Requirement: The skill shows the drawing

No executable check: this is guidance for Claude in `SKILL.md`; the tests check only that the text is there.

The `cswap-switch` skill SHALL tell Claude to show the drawing of the queue as it is, in a code block and in the language of the user, and SHALL tell it not to make a table of it. It SHALL name what stands around the drawing and has to be told too: a pause, a proposed new order, a failed switch, and usage that cannot be read.

#### Scenario: The user asks for the queue

- **WHEN** the user asks to see the queue
- **THEN** Claude shows the drawing, and not a table

---
### Requirement: The time to the next look follows the distance

The time from one read of cswap to the next SHALL depend on how far the account in use is from the next percentage that matters: 10 minutes when that is more than 15 points away, 2 minutes from 15 points on, and 1 minute from 5 points on. This holds for the hooks at a break and for the looks in the background. The percentages that matter are the reminders of the account that are still to come, its limit until it has been left, and the default limit for its 5-hour window when that resets in more than 1 hour. In the last hour before the weekly reset only the percentage at which the account is left then counts for the week, and the one that the account has of its own for that hour. When the usage of the account in use is not known, the time SHALL be 2 minutes. An interval that the user named for a `switch-at` SHALL hold instead: launchd keeps to it, and each of its looks reads.

A look in the background that is not due SHALL end without a read, unless a switch has an open result or the end time of a `switch-at` has come. Only such a look switches by itself. So when the stored usage has reached the percentage at which the account is left, a look SHALL be due 1 minute after the last one in the background, whoever else has read cswap meanwhile. A switch that has failed SHALL NOT make looks more frequent than that.

#### Scenario: The distance to the next percentage

- **WHEN** the account in use comes near a percentage that matters
- **THEN** cswap is read more often

##### Example: Three steps

- **GIVEN** a queue with a default limit of 98%, and a reminder for the account in use at 80%
- **WHEN** the account in use is at 64.9%, 65%, 75%, 80%, 83%, 93% and 98%, and without the reminder at 80%
- **THEN** the times are 10, 2, 1, 10, 2, 1 and 1 minutes, and 10 without the reminder

##### Example: What counts

- **GIVEN** a running queue with the account at 99%, one with a limit of 53% at 50%, one at 94% of 5 hours that reset in 3 hours and in 30 minutes, and one in its last hour
- **WHEN** the time to the next look is worked out
- **THEN** it is 1 minute for the first three, and 10 minutes for the 5 hours that reset soon and for the last hour at 79%

##### Example: Breaks

- **GIVEN** a queue, a reminder at 80%, and a break every minute
- **WHEN** the account in use is at 50%, after 20 minutes at 68%, and after 30 minutes at 77%
- **THEN** cswap is read every 10 minutes, then every 2, and then every minute

##### Example: In the background

- **GIVEN** a running queue, whose look launchd starts every minute, sometimes 2 seconds early
- **WHEN** the account in use is at 50%, after 10 minutes at 84%, and after 20 minutes at 94%
- **THEN** cswap is read every 10 minutes, then every 2, and then every minute

##### Example: Others read all the time

- **GIVEN** a registered switch at 95%, without an interval and with one of an hour, and someone who reads cswap half a minute before each look
- **WHEN** the account is at 97%
- **THEN** the switch is made

##### Example: After a failed switch

- **GIVEN** a running queue and whose switch has failed because of the 5 hours
- **WHEN** the 5 hours have reset and the week is at 30%
- **THEN** cswap is read every 10 minutes

---
### Requirement: A look in the background holds up nobody

A look in the background SHALL read cswap without the lock of the queue, with 30 seconds for each read, also for the one after its own switch, so that a command of the user does not wait for it. When the queue that is stored has changed until the read is done, by the user or by a reading of someone else, the list SHALL NOT be used: the look SHALL end when it is not due any more, and otherwise read the accounts again with the lock and go by that. Before it switches, or ends a `switch-at` because of what the list says, it SHALL read the accounts again with the lock, and decide by that. It need not do so when the list shows that someone has switched by hand, or when the end time of the `switch-at` has come.

#### Scenario: A slow background look

- **WHEN** something changes while a look in the background reads cswap
- **THEN** what has changed counts

##### Example: A command of the user meanwhile

- **GIVEN** a running queue with a at 98%
- **WHEN** the user pauses the queue during the read of a look
- **THEN** the command works at once, the queue is paused, and nothing is switched

##### Example: A switch by hand meanwhile

- **GIVEN** the same
- **WHEN** the user switches to c by hand right after the first read
- **THEN** the second read finds it, the queue is paused, and nothing is switched

##### Example: A switch of the user meanwhile

- **GIVEN** a running queue with a at 90%
- **WHEN** the user switches to c with the queue during the read of a look
- **THEN** the queue goes on with c, and does not say that someone switched by hand

##### Example: Another reading meanwhile

- **GIVEN** a running queue with a at 98%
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

---
### Requirement: A line for the user comes at a break

The `Stop` hook SHALL show a line only when its input has both `background_tasks` and `session_crons` and both are empty. It SHALL read cswap only at such a break, and only when the next look is due ("The time to the next look follows the distance"). It SHALL NOT switch and SHALL NOT start anything that switches. The line SHALL be one line at the end of the answer that does not make Claude go on. It SHALL come once on the whole Mac. In a session of `claude -p` or of the SDK nothing SHALL be shown, because nobody reads it there and the line would be used up. When the queue was paused or has a new order, the line that says so SHALL also say that after an agreement the queue switches by itself, and at which percentage.

#### Scenario: A task is running

- **WHEN** a session ends its answer while a background task or a scheduled task exists, or when the input does not say
- **THEN** nothing is shown and cswap is not read

##### Example: No break without two empty lists

- **GIVEN** a reminder is due
- **WHEN** the input has one background task, one scheduled task, or one list is missing
- **THEN** the hook prints nothing and cswap is not called

#### Scenario: Two sessions at the same moment

- **WHEN** two sessions reach a break at the same moment and a line is due
- **THEN** one of them shows it

##### Example: Eight hooks and one line

- **GIVEN** a reminder is due
- **WHEN** eight hooks run at the same time
- **THEN** one of them prints it, as one `systemMessage` and nothing that makes Claude go on

#### Scenario: The queue waits for the user

- **WHEN** a queue was paused, or its resets have changed
- **THEN** the line says what an agreement to it means

##### Example: It switches by itself then

- **GIVEN** a queue with a default limit of 98%
- **WHEN** the user switches by hand, and in another case the resets change
- **THEN** both lines say that the queue switches by itself at 98%

---
### Requirement: Claude learns with the next prompt what waits for the user

The next prompt in the session that showed that the queue has paused, or that it proposes a new order, SHALL tell Claude so, once, if it still holds. A reminder needs no answer, so Claude SHALL NOT be told of it. The text SHALL name the MCP tool that asks the user in a dialog, with its action, and SHALL name the command only for a client without that dialog, after the user has seen the order and the percentage.

The text SHALL be given with a prompt that the user wrote. A prompt that is recognised as another one SHALL NOT use it up. These are recognised, and only these: a message of another session, an agent or a teammate, a task notification, the message about a switch, and the prompt with which Claude Code goes on after a reset. Claude Code does not tell a hook where a prompt comes from, so others cannot be recognised. The text SHALL therefore say that only the user's own words count.

The text can wait for some time, and Claude can have asked something else meanwhile. So it SHALL say when the line was shown, and SHALL NOT say that it was the last answer. It SHALL say that a yes to something that Claude has asked after that time does not count, and that Claude then asks the user again. When the queue is paused, the text about a new order SHALL say that the queue stays paused. It SHALL NOT promise a dialog or a switch.

#### Scenario: The next prompt

- **WHEN** the user writes something in the session that showed the line
- **THEN** Claude is told once, and that it goes on with the prompt if that does not answer it

##### Example: Once and only in that session

- **GIVEN** session s1 showed that the queue has paused
- **WHEN** a prompt comes in s2, then two prompts in s1
- **THEN** only the first prompt in s1 gets the text

#### Scenario: An agreement goes through the dialog

- **WHEN** the queue is paused or has a new order, and the user writes something
- **THEN** Claude is told to use the tool that asks in the dialog

##### Example: The tool with its action

- **GIVEN** a queue with a default limit of 98% that was paused by a switch by hand; in another case its resets have changed
- **WHEN** the next prompt comes
- **THEN** the text names `cswap_queue_change` with `resume`, or with `set`, and 98%, and the command only for a client without the dialog

##### Example: Other texts about going on

- **GIVEN** the same paused queue
- **WHEN** `queue switch` is refused, or `set` is made while it is paused
- **THEN** the output names the tool, and not the command alone

#### Scenario: A prompt that is not the user's

- **WHEN** the first prompt after the line comes from someone else
- **THEN** the text waits for the user's prompt

##### Example: Left for the user

- **GIVEN** session s1 showed that the queue has paused
- **WHEN** a message of another session, one of an agent, one of a teammate, a task notification, the message about a switch, and the prompt after a reset arrive, and then the user writes
- **THEN** only the last prompt gets the text

##### Example: It cannot be told

- **GIVEN** session s1 showed that the queue has paused
- **WHEN** a prompt without any known form comes
- **THEN** it gets the text, which says that a message of another session, an agent or a plugin does not count

#### Scenario: Another prompt comes in between

- **WHEN** the line was shown, a prompt of someone else was answered, and then the user says yes
- **THEN** Claude can tell that the yes may be meant for something else

##### Example: Three hours later

- **GIVEN** session s1 showed at 08:00 that the queue has paused, and a message of an agent came after it
- **WHEN** the user writes yes at 11:00
- **THEN** the text names 08:00, does not say that it was the last answer, and says to ask again when Claude has asked something else since then

#### Scenario: A new order while the queue is paused

- **WHEN** a queue has a new order and is paused
- **THEN** the text about the order promises neither a dialog nor a switch

##### Example: Paused by hand

- **GIVEN** a queue whose resets have changed, and that was paused by a switch by hand
- **WHEN** the order is shown at a break, and the user writes something
- **THEN** both texts say that the queue stays paused, and neither says that it then switches by itself

---
### Requirement: A switch comes from the queue or from the user

An account SHALL be switched only by `queue switch`, which Claude runs after the user has named the account, or by the background look of a queue that runs. Before a switch, the program SHALL read cswap. When that fails, `queue switch` SHALL try once more, and then say that the same yes can be given again. The program SHALL refuse a target that is at 99% or more or whose usage is unknown. It SHALL refuse one at its limit or at the default limit of its 5 hours, because the queue would leave it again by itself, and SHALL say so. Below that the choice of the user SHALL count, also for an account that the queue does not offer. Without an active account in that list, nothing SHALL be switched. A list that was read without the lock SHALL be used only when the queue has not changed since that read began. The start of a switch SHALL be in `history.jsonl` before `cswap switch` is called, as a switch of which it is not known whether it worked; when it cannot be written, nothing SHALL be switched. When cswap reports success, the line SHALL say that the switch worked before the program reads cswap again, so that a stop in between does not lose it. After that the program SHALL read cswap again and tell all sessions. A switch that has certainly failed SHALL leave no line. One switch SHALL give one line and one notice, also when the program was stopped in between.

#### Scenario: The user agreed

- **WHEN** `queue switch <account>` runs
- **THEN** that account is in use, and history and notice name both accounts

##### Example: One switch

- **GIVEN** a is in use at 85% and b is at 40%
- **WHEN** `queue switch b` runs
- **THEN** cswap is called once to switch to b, the queue says that b is in use, and `history.jsonl` has one line

##### Example: A full account is refused

- **GIVEN** c is at 99%
- **WHEN** `queue switch c` runs
- **THEN** nothing is switched, and the answer says why

#### Scenario: Stopped in the middle

- **WHEN** the program is stopped after it called cswap and before it stored the result
- **THEN** the next look finds out whether the switch worked, and does not repeat one that did

##### Example: The switch had worked

- **GIVEN** the stored queue says that a switch from a to b was started
- **WHEN** the next look sees that b is in use
- **THEN** the queue goes on with b, and `history.jsonl` has the switch

##### Example: Everything but the queue was stored

- **GIVEN** the program ended after it wrote the history and the notice of a switch to b
- **WHEN** the next look, a minute or a day later, sees b in use
- **THEN** the queue goes on with b, the history still has one line, and no session gets the notice twice

##### Example: Stopped while a switch may still be running

- **GIVEN** `cswap switch b` did not end in time, and it is not known whether it worked
- **WHEN** `queue stop` runs, a new queue is set, and `queue switch c` runs 2 and 3 minutes after the start of the switch to b
- **THEN** the history has the switch to b as one of unknown result, and the one to c is refused the first time and made the second time

##### Example: Stopped before the list was read

- **GIVEN** `cswap switch b` reported success, and the program was stopped before it could read the list
- **WHEN** the next look, a day later, sees b in use
- **THEN** the queue goes on with b, and the history has one line, with the time at which cswap reported it

##### Example: The start cannot be written

- **GIVEN** a history that cannot be written
- **WHEN** `queue switch b` runs
- **THEN** cswap gets no `switch`, the output says why, and the queue is as before

#### Scenario: No active account

- **WHEN** `queue switch` runs and cswap reports no active account
- **THEN** nothing is switched, and the output says why

##### Example: The user agreed

- **GIVEN** a queue of a, b and c, and a cswap that reports no active account
- **WHEN** `queue switch b` runs
- **THEN** cswap gets no `switch`, and the queue still runs

#### Scenario: The user names an account that is not offered

- **WHEN** `queue switch` names an account at the limit, and in another case one that is skipped or has less than 10% left
- **THEN** the first is refused with the reason, and the second one is taken

##### Example: At the limit

- **GIVEN** a queue with a default limit of 98%, and b at 98%
- **WHEN** `queue switch b` runs, and again with b at 97%
- **THEN** the first is refused, because the queue would leave b again by itself, and the second is made

#### Scenario: The queue changes during a read

- **WHEN** the queue changes while another command waits for cswap
- **THEN** the older list changes nothing

##### Example: A switch while the queue is shown

- **GIVEN** `queue show` waits for cswap
- **WHEN** `queue switch b` is made before the answer comes, which still has a as active
- **THEN** the queue says that b is in use, and is not paused

#### Scenario: Whatever happens

- **WHEN** looks, answers, changes, switches by hand, failures and crashes come in any order
- **THEN** no account is switched that the user did not agree to, and the limits on frequent switching hold

##### Example: Random sequences

- **GIVEN** 40 sequences of 50 random steps with fixed seeds, some with a second process or a stop at any moment
- **WHEN** each step has been made
- **THEN** every switch went to an account that the user had agreed to, none came within 3 minutes of another one, none was a fourth in an hour without `queue resume`, the history has each switch once, and after a look the queue names the account in use

#### Scenario: The first read fails

- **WHEN** `queue switch` cannot read cswap at the first try
- **THEN** it tries once more before it gives up

##### Example: One slow answer

- **GIVEN** a cswap that does not answer in time once, and in another case twice
- **WHEN** `queue switch b` runs
- **THEN** the first switches to b, and the second switches nothing and says that the same yes can be given again

---
### Requirement: The queue switches by itself at the limit

While a queue runs, a LaunchAgent SHALL start one look every minute, which ends by itself, and at once when it is not due ("The time to the next look follows the distance"). It SHALL switch when the account in use has reached its limit, without a question, and only then, and only to an offered account. Quota of another account that expires SHALL NOT be a reason. 100% SHALL mean that the limit was really reached: the account shows at least 99%, and Claude Code logged the error of a request that this limit stopped. When a look finds that the clock of the Mac was set back, an error that is logged after that SHALL count as well. When the clock went back by less than the time since the look before, no look can find that, and an error can be missed. Errors from up to 10 minutes before the look that notices it, and those of a clock that was ahead, can count too, also ones of the account before; they still have to name the reset of the window in use. In the last hour before the 7-day reset of the account in use, its 7-day usage SHALL be a reason only when the limit was really reached, or a limit that the account has of its own for that hour (capability `account-limits`). When cswap cannot be read again after the logs were searched, this look SHALL NOT switch. The LaunchAgent SHALL NOT exist after the queue has ended or was stopped. There is one for all Claude config folders of a user, so one that belongs to another folder SHALL NOT be used, changed or removed, and a queue here SHALL be refused with that reason. A failed switch SHALL be tried again after 1, 2, 5 and then every 10 minutes.

#### Scenario: Limit at night

- **WHEN** the account in use reaches its limit and nobody is there
- **THEN** the next look takes the next account and tells the sessions

##### Example: At 98 percent

- **GIVEN** a is at 98%, b is full and c is at 10%
- **WHEN** a background look runs
- **THEN** c is in use

##### Example: Below 98 percent nothing is switched

- **GIVEN** a is at 97%, and b expires within 1 day
- **WHEN** a background look runs
- **THEN** a stays in use

##### Example: The clock goes back

- **GIVEN** a queue with a default limit of 100%, a at 100%, and a clock that goes back by 30 minutes
- **WHEN** the limit of a stops a request 2 minutes later
- **THEN** the next look switches to b

#### Scenario: The real limit

- **WHEN** the account in use may be used up, by a limit of 100% or in the last hour before its reset
- **THEN** it is left only after a request was stopped by its limit

##### Example: The last hour needs a stopped request

- **GIVEN** a shows 100% and resets in 50 minutes
- **WHEN** a background look runs before and after Claude Code logged that the weekly limit of a stopped a request
- **THEN** only the second one switches

##### Example: The accounts cannot be read again

- **GIVEN** a queue with a default limit of 100%, a at 100%, and a request of a that was stopped by its limit
- **WHEN** cswap answers before the logs are searched and not after it, and answers again 2 minutes later
- **THEN** the first look switches nothing, and the second one switches to b

#### Scenario: No queue

- **WHEN** the queue has ended, or was removed
- **THEN** nothing of the queue is registered with launchd

##### Example: Registered only while there is a queue

- **GIVEN** no queue
- **WHEN** one is set, and then stopped
- **THEN** the LaunchAgent exists only in between

#### Scenario: A queue that an older version set to wait

- **WHEN** a stored queue, also the one that `undo` would bring back, was set to wait for an answer before each switch
- **THEN** it is paused and says so once, and switches only after the user lets it go on

##### Example: Paused after the update

- **GIVEN** a running queue that version 0.10 stored to wait, with a at 99%
- **WHEN** a background look runs, two breaks come, and then `queue resume` runs
- **THEN** nothing is switched at first, the first break says that queues switch by themselves now, and the queue runs after `resume`

##### Example: Still readable for an open session

- **GIVEN** a queue that this version has set
- **WHEN** a session that is still open with version 0.10 reads the file
- **THEN** it finds `askAt` and `goOnWithoutAnswer`, and a running queue

#### Scenario: Switches that fail

- **WHEN** cswap cannot switch
- **THEN** the next attempts wait longer each time

##### Example: One, two, five, ten

- **GIVEN** a at its limit, and every switch fails
- **WHEN** a background look runs every minute for half an hour
- **THEN** attempts come at the minutes 0, 1, 3, 8, 18 and 28

#### Scenario: A queue in another config folder

- **WHEN** another Claude config folder has a queue
- **THEN** there can be none here, and nothing here touches the job of the other one

##### Example: Neither used nor removed

- **GIVEN** a LaunchAgent for the config folder `/other`
- **WHEN** `queue set a b`, `queue pause`, `queue stop`, `switch-at --cancel` and a session start run here
- **THEN** the first is refused and names `/other`, and the LaunchAgent is the same after all of them
