## MODIFIED Requirements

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
