## MODIFIED Requirements

### Requirement: A switch by hand pauses the queue

When cswap reports another account in use than the queue holds, the queue SHALL pause and ask, and SHALL NOT switch back. When cswap reports none, nothing SHALL change. A switch of the queue explains that its target is in use. What it explains depends on what is known about it, and there are only these three cases:

- cswap reported success, or the program has seen the target in use after its own switch: the change is that switch, however much time has passed.
- Nobody knows the result, because the program was stopped or cswap did not answer: the change counts as that switch for 10 minutes from its start. After that the queue SHALL pause, and the text SHALL say that nobody has seen the result. It SHALL NOT say that someone switched by hand, because that is not known either. The history SHALL keep the switch as one of unknown result, and it counts from its start. When a look more than 2 minutes after its start has seen the account from before, a change after the 10 minutes is one by hand.
- The switch has certainly failed: a change after it is one by hand.

When it is known that a switch worked, and cswap then has another account in use, the user has switched by hand after it. The queue SHALL pause and SHALL name the target of the switch as the account that was left, and the switch SHALL explain nothing any more. The registered switch of `switch-at`, and `switch-at` in a terminal, SHALL use the same rule. When the list right after `cswap switch` has another account than the target in use, the switch has failed, whatever cswap reported. When the account in use is not in the queue, the queue SHALL pause, and nothing SHALL be switched without an answer.

A `switch-at` in a terminal can switch while the queue runs. The queue SHALL pause then too, but the text SHALL name `switch-at` and SHALL NOT say that someone switched by hand. It is the reason only when the last switch in the history is one of `switch-at` from the account that the queue holds to the one in use now, and is not older than the time since which the queue has held that account. A registered switch of `switch-at` is not such a queue: it ends and says which account is active, or names `switch-at` when its own switch had worked before. When nobody knows the result of that switch, the 10 minutes and the 2 minutes above SHALL count for it in the same way. `switch-at` reads the accounts right before its switch, so when that has worked, it is the reason also when the queue has an earlier attempt to the same account with an unknown result. When it has worked, and the queue still held the account from before at a look more than 2 minutes after that, someone has gone back, and a change after that is one by hand.

#### Scenario: Switched by hand

- **WHEN** the user switches with cswap
- **THEN** the queue is paused, and the next break shows one line that says so

##### Example: Paused and told once

- **GIVEN** a is in use and the user switches to c by hand
- **WHEN** two breaks follow
- **THEN** the first one says that the queue is paused and why, the second one nothing

#### Scenario: After a restart

- **WHEN** the Mac restarts and cswap names the account that the file holds
- **THEN** the queue goes on with its order, its asked points and the time of its last switch

##### Example: Everything is in the file

- **GIVEN** a queue that asked at 80%
- **WHEN** another process reads the file and looks again
- **THEN** it asks nothing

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

- **GIVEN** a queue that goes on, a switch to b of which it is not known whether it worked, and b that was then removed
- **WHEN** the next look sees b in use, at 99%
- **THEN** the queue is paused because b is not in the queue, and no other switch follows

#### Scenario: A started switch without a result

- **WHEN** the program was stopped after it had stored the start of a switch
- **THEN** a change to its target counts as that switch for 10 minutes only

##### Example: A day later

- **GIVEN** the stored queue says that a switch from a to b was started, and nothing more
- **WHEN** the user switches to b by hand a day later
- **THEN** the queue is paused because b is in use after a switch to b of which nobody has seen the result, the history has that switch as one of unknown result, and nobody is told that the queue switched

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

- **GIVEN** a queue that goes on, and a program that was stopped after it had written that its switch from a to b worked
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
- **WHEN** the queue sees b in use 9 minutes after its start, 11 minutes after it, and 11 minutes after it when it has seen a after 3 minutes
- **THEN** the first text names `switch-at`, the second says that nobody has seen the result, and the third says that the account was changed by hand
