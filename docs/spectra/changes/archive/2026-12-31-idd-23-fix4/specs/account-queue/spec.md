## MODIFIED Requirements

### Requirement: A switch needs an answer or a queue that goes on

An account SHALL be switched only by `queue switch`, which Claude runs after the user agreed, or by the background look of a queue that the user set to go on without an answer. Before a switch, the program SHALL read cswap. When that fails, `queue switch` SHALL try once more, and then say that the same yes can be given again. The program SHALL refuse a target that is at 99% or more or whose usage is unknown. Below 99% the choice of the user SHALL count, also for an account that the queue does not offer. Only a queue that goes on without an answer SHALL refuse one at the percentage at which it leaves an account, because it would leave it again by itself, and SHALL say so. Without an active account in that list, nothing SHALL be switched. A list that was read without the lock SHALL be used only when the queue has not changed since that read began. The start of a switch SHALL be in `history.jsonl` before `cswap switch` is called, as a switch of which it is not known whether it worked; when it cannot be written, nothing SHALL be switched. When cswap reports success, the line SHALL say that the switch worked before the program reads cswap again, so that a stop in between does not lose it. After that the program SHALL read cswap again and tell all sessions. A switch that has certainly failed SHALL leave no line. One switch SHALL give one line and one notice, also when the program was stopped in between.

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

#### Scenario: No answer

- **WHEN** the user does not answer and the queue does not go on by itself
- **THEN** the account stays in use, also at its limit

##### Example: The background look of a queue that waits

- **GIVEN** a is at 100% and the queue does not go on without an answer
- **WHEN** a background look is started all the same
- **THEN** nothing is switched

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

- **WHEN** `queue switch` names an account at the percentage at which the queue leaves an account, but below 99%
- **THEN** a queue that waits for answers takes it, and one that goes on without an answer refuses it and says why

##### Example: A queue that waits takes it

- **GIVEN** a queue that waits and leaves an account at 60%, b at 98.5% and c at 65%
- **WHEN** `queue switch c` runs, and `queue switch b` 4 minutes later
- **THEN** both are made, and no question comes at the next break

##### Example: A queue that goes on refuses it

- **GIVEN** a queue that goes on and leaves an account at 98%, and b at 98%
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

### Requirement: Frequent switching is prevented

The program SHALL refuse a switch within 3 minutes of the last one. The time counts from the moment at which cswap reported the switch, or, without such a report, at which the new account was seen in use. A switch of which it is not known whether it worked SHALL count from its start. After the third switch within 1 hour, the queue SHALL pause and ask. `queue resume` SHALL NOT forget these switches: until the hour is over, the queue pauses again after each further one. Both SHALL also count the switches that an earlier queue or a `switch-at` made, also after `queue stop`, because they are what gets accounts flagged.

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

#### Scenario: Another queue

- **WHEN** a queue is stopped or has ended, and another one is set or registered
- **THEN** the switches of the last hour still count

##### Example: Stopped and set again

- **GIVEN** switches at 08:00 and 08:20, and a queue that was stopped and set again at 08:21
- **WHEN** `queue switch` runs at 08:22 and at 08:24
- **THEN** the first is refused, and after the second the queue is paused

---

### Requirement: A switch by hand pauses the queue

When cswap reports another account in use than the queue holds, the queue SHALL pause and ask, and SHALL NOT switch back. When cswap reports none, nothing SHALL change. A switch of the queue explains that its target is in use. What it explains depends on what is known about it, and there are only these three cases:

- cswap reported success, or the program has seen the target in use after its own switch: the change is that switch, however much time has passed.
- Nobody knows the result, because the program was stopped or cswap did not answer: the change counts as that switch for 10 minutes from its start. After that the queue SHALL pause, and the text SHALL say that nobody has seen the result. It SHALL NOT say that someone switched by hand, because that is not known either. The history SHALL keep the switch as one of unknown result, and it counts from its start. When a look more than 2 minutes after its start has seen the account from before, a change after the 10 minutes is one by hand.
- The switch has certainly failed: a change after it is one by hand.

When it is known that a switch worked, and cswap then has another account in use, the user has switched by hand after it. The queue SHALL pause and SHALL name the target of the switch as the account that was left, and the switch SHALL explain nothing any more. The registered switch of `switch-at`, and `switch-at` in a terminal, SHALL use the same rule. When the list right after `cswap switch` has another account than the target in use, the switch has failed, whatever cswap reported. When the account in use is not in the queue, the queue SHALL pause, and nothing SHALL be switched without an answer.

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

---

### Requirement: Claude learns of the question with the next prompt

The next prompt in the session that showed a question SHALL give Claude the question and the command that carries it out, once, if the question is still open. The same SHALL hold for a pause and for a new order. For a queue that goes on without an answer, the text about these two SHALL name the MCP tool that asks the user in a dialog, with its action, and SHALL name the command only for a client without that dialog, after the user has seen the order and the percentage.

The text SHALL be given with a prompt that the user wrote. A prompt that is recognised as another one SHALL NOT use it up. These are recognised, and only these: a message of another session, an agent or a teammate, a task notification, the message about a switch, and the prompt with which Claude Code goes on after a reset. Claude Code does not tell a hook where a prompt comes from, so others cannot be recognised. The text SHALL therefore say that only the user's own words count.

The text can wait for some time, and Claude can have asked something else meanwhile. So it SHALL say when the question was shown, and SHALL NOT say that it was the last answer. It SHALL say that a yes to something that Claude has asked after that time does not count, and that Claude then asks the user again. When the queue is paused, the text about a new order SHALL say that the queue stays paused. It SHALL NOT promise a dialog or a switch.

#### Scenario: The next prompt

- **WHEN** the user writes something in the session that showed the question
- **THEN** Claude gets the question once, and is told to go on with the prompt if that does not answer it

##### Example: Once and only in that session

- **GIVEN** session s1 showed the question
- **WHEN** a prompt comes in s2, then two prompts in s1
- **THEN** only the first prompt in s1 gets the question

#### Scenario: A queue that goes on waits for the user

- **WHEN** a queue that goes on without an answer is paused or has a new order, and the user writes something
- **THEN** Claude is told to use the tool that asks in the dialog

##### Example: The tool with its action

- **GIVEN** a queue that goes on and leaves an account at 98%, and that was paused by a switch by hand; in another case its resets have changed
- **WHEN** the next prompt comes
- **THEN** the text names `cswap_queue_change` with `resume`, or with `set`, and 98%, and the command only for a client without the dialog

##### Example: Other texts about going on

- **GIVEN** the same paused queue
- **WHEN** `queue switch` is refused, or `set` is made while it is paused
- **THEN** the output names the tool, and not the command alone

#### Scenario: A prompt that is not the user's

- **WHEN** the first prompt after the question comes from someone else
- **THEN** the text waits for the user's prompt

##### Example: Left for the user

- **GIVEN** session s1 showed the question
- **WHEN** a message of another session, one of an agent, one of a teammate, a task notification, the message about a switch, and the prompt after a reset arrive, and then the user writes
- **THEN** only the last prompt gets the text

##### Example: It cannot be told

- **GIVEN** session s1 showed the question
- **WHEN** a prompt without any known form comes
- **THEN** it gets the text, which says that a message of another session, an agent or a plugin does not count

#### Scenario: Another prompt comes in between

- **WHEN** the question was shown, a prompt of someone else was answered, and then the user says yes
- **THEN** Claude can tell that the yes may be meant for something else

##### Example: Three hours later

- **GIVEN** session s1 showed the question at 08:00, and a message of an agent came after it
- **WHEN** the user writes yes at 11:00
- **THEN** the text names 08:00, does not say that it was the last answer, and says to ask again when Claude has asked something else since then

#### Scenario: A new order while the queue is paused

- **WHEN** a queue that goes on has a new order and is paused
- **THEN** the text about the order promises neither a dialog nor a switch

##### Example: Paused by hand

- **GIVEN** a queue that goes on, whose resets have changed, and that was paused by a switch by hand
- **WHEN** the order is shown at a break, and the user writes something
- **THEN** both texts say that the queue stays paused, and neither says that it then switches by itself
