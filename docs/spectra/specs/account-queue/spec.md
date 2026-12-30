# account-queue Specification

## Purpose

A queue of accounts that goes round: which account comes next, when the user is asked, and how a switch is carried out.

### Words used here

- **used**: the percentage of a window that `cswap list` reports as current. A percentage that cswap marks as old, or that is from before a reset, is unknown.
- **offered account**: an account that the queue may name by itself. Its usage is known, at least 10% of its 7-day quota is left for at least 1 more hour, and both windows are below 99% and below the percentage at which the queue leaves an account. An account at its 5-hour limit is offered again when that window has reset.
- **next account**: the first account in the list that is not in use and is an offered account.
- **break**: the end of an answer in a session that has no background task and no scheduled task.
- **look**: one read of cswap that brings the stored queue up to date.

## Requirements

### Requirement: The order follows the resets

The queue SHALL be a list of accounts that the user agreed to. When the 7-day window of an account resets, the account SHALL move to the end. An account that is not offered SHALL keep its place. When a reset time differs by more than 1 hour from the expected one and sorting by reset gives another order, the queue SHALL ask the user and keep the present order until the user sets another one.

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
- **THEN** the account moves to the end of the list, and nothing is asked

##### Example: The account that reset goes to the end

- **GIVEN** the list a, b, c, where b resets on Wednesday
- **WHEN** the queue looks on Thursday and cswap reports the reset of b one week later
- **THEN** the list is a, c, b

#### Scenario: An extra reset

- **WHEN** windows reset early and at new times that give another order
- **THEN** the user is told the new order and asked, and the order stays until the user sets another one

##### Example: The new order is only proposed

- **GIVEN** the list a, b, c in the order of their resets
- **WHEN** cswap reports that c now resets first
- **THEN** the list stays a, b, c, and the question names the order c, a, b

---
### Requirement: The queue asks for a reason and once

The queue SHALL ask when the account in use reached 80% of its 7-day window, or the percentage that the user set, and once more at 95%. In the last hour before the 7-day reset of the account in use, its 7-day usage SHALL NOT be a reason. The queue SHALL ask once at 95% of the 5-hour window, when that resets in more than 1 hour. It SHALL also ask when an offered account has quota that expires before that of the account in use, once each at 2 days, 1 day and 12 hours before its reset. When several points have passed, one question SHALL be asked. Each point SHALL count once on the whole Mac for each window. A reset SHALL NOT be a reason. Without an offered account the queue SHALL NOT ask, and the point SHALL stay open.

#### Scenario: The percentage is reached

- **WHEN** the account in use reaches the percentage at which the queue asks
- **THEN** one question is asked, and the next one comes at 95%

##### Example: Asked at 80 and at 95

- **GIVEN** a is in use and b is offered
- **WHEN** a is at 79%, 81%, 90%, 96% and 98% in five looks
- **THEN** questions come at 81% and at 96%

#### Scenario: Two points passed

- **WHEN** an unused account came within 2 days and then within 1 day of its reset without a break
- **THEN** one question is asked

##### Example: Only the latest point is asked

- **GIVEN** b resets in 20 hours and a in 4 days, and nothing was asked yet
- **WHEN** the queue looks twice
- **THEN** one question is asked, and the next one about b comes 12 hours before its reset

#### Scenario: Little is left

- **WHEN** the only other account has less than 10% left
- **THEN** nothing is asked, and the point stays open

##### Example: Six percent are not offered

- **GIVEN** a is at 85% and b is at 94%
- **WHEN** the queue looks, and later b is at 5%
- **THEN** nothing is asked at first, and the question comes later

#### Scenario: Unknown usage

- **WHEN** cswap cannot say how much an account has used
- **THEN** its usage is no reason to ask, and the account is not offered

##### Example: An old reading decides nothing

- **GIVEN** cswap marks the 90% of a as old
- **WHEN** the queue looks
- **THEN** nothing is asked

#### Scenario: Shortly before the reset

- **WHEN** the 7-day window of the account in use resets within 1 hour
- **THEN** its quota may be used up, and its 7-day usage is no reason to ask

##### Example: The last hour

- **GIVEN** a is at 97% and resets in 50 minutes
- **WHEN** the queue looks
- **THEN** nothing is asked

#### Scenario: The 5-hour window

- **WHEN** the 5-hour window of the account in use is at 95% or more
- **THEN** it is a reason only when it resets in more than 1 hour

##### Example: A reset within the hour is waited for

- **GIVEN** the 5-hour window of a is at 96%
- **WHEN** it resets in 50 minutes, and in another case in 3 hours
- **THEN** nothing is asked in the first case, and one question in the second

---
### Requirement: The question comes at a break

The `Stop` hook SHALL ask only when its input has both `background_tasks` and `session_crons` and both are empty. It SHALL read cswap only at such a break, and only when 10 minutes have passed since the last look. It SHALL NOT switch and SHALL NOT start anything that switches.

#### Scenario: A task is running

- **WHEN** a session ends its answer while a background task or a scheduled task exists, or when the input does not say
- **THEN** nothing is asked and cswap is not read

##### Example: No break without two empty lists

- **GIVEN** a question is due
- **WHEN** the input has one background task, one scheduled task, or one list is missing
- **THEN** the hook prints nothing and cswap is not called

#### Scenario: Two sessions at the same moment

- **WHEN** two sessions reach a break at the same moment and a question is due
- **THEN** one of them shows it

##### Example: Eight hooks and one question

- **GIVEN** a question is due
- **WHEN** eight hooks run at the same time
- **THEN** one of them prints it

---
### Requirement: The user sees one line

The question SHALL be one line at the end of the answer that does not make Claude go on. It SHALL name the reason, the account to go to, what is left there, when that expires, and how many other sessions are working. When that number cannot be found, the line SHALL say so.

#### Scenario: A question is shown

- **WHEN** a question is due at a break
- **THEN** the hook prints one `systemMessage` and nothing that makes Claude go on

##### Example: The line at 81 percent

- **GIVEN** a is at 81%, b is at 40%, and two other sessions are working
- **WHEN** the hook runs at a break
- **THEN** the line names a and 81%, b with 60% left and its reset, and two other sessions

##### Example: The number of sessions is unknown

- **GIVEN** a question is due and `claude agents` fails
- **WHEN** the hook runs at a break
- **THEN** the line says that it is not known how many other sessions are working

---
### Requirement: Claude learns of the question with the next prompt

The next prompt in the session that showed a question SHALL give Claude the question and the command that carries it out, once, if the question is still open.

#### Scenario: The next prompt

- **WHEN** the user writes something in the session that showed the question
- **THEN** Claude gets the question once, and is told to go on with the prompt if that does not answer it

##### Example: Once and only in that session

- **GIVEN** session s1 showed the question
- **WHEN** a prompt comes in s2, then two prompts in s1
- **THEN** only the first prompt in s1 gets the question

---
### Requirement: An ordinary end of an answer costs almost nothing

Without a queue, or before the next look is due, the `Stop` hook SHALL start no program.

#### Scenario: Nothing is due

- **WHEN** a session ends its answer without a queue, or less than 10 minutes after the last look
- **THEN** the wrapper ends after a few file tests

##### Example: No program on the path

- **GIVEN** a `PATH` without any program
- **WHEN** the wrapper runs `queue-ask` without `next-look`, and with one in the future
- **THEN** it exits 0 both times without starting the plugin's program

---
### Requirement: A switch needs an answer or a queue that goes on

An account SHALL be switched only by `queue switch`, which Claude runs after the user agreed, or by the background look of a queue that the user set to go on without an answer. Before a switch, the program SHALL read cswap, and SHALL refuse a target that is at 99% or more or whose usage is unknown. After it, the program SHALL read cswap again, add one line to `history.jsonl`, and tell all sessions.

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

---
### Requirement: Frequent switching is prevented

The program SHALL refuse a switch within 3 minutes of the last one. After the third switch within 1 hour, the queue SHALL pause and ask. Both SHALL also count the switches that an earlier queue or a registered `switch-at` made, also after `queue stop`, because they are what gets accounts flagged.

#### Scenario: Shortly after a switch

- **WHEN** `queue switch` is run within 3 minutes of the last switch
- **THEN** nothing is switched, and the output says when it is possible

##### Example: Two minutes later

- **GIVEN** a switch was made at 08:00
- **WHEN** `queue switch` runs at 08:02
- **THEN** it is refused and names 08:03

#### Scenario: Many switches

- **WHEN** the third switch within 1 hour was made
- **THEN** the queue is paused, says why, and switches nothing more until the user resumes it

##### Example: The third within an hour

- **GIVEN** switches at 08:00 and 08:20
- **WHEN** a third one is made at 08:40
- **THEN** it is carried out and the queue is paused

#### Scenario: Another queue

- **WHEN** a queue is stopped or has ended, and another one is set or registered
- **THEN** the switches of the last hour still count

##### Example: Stopped and set again

- **GIVEN** switches at 08:00 and 08:20, and a queue that was stopped and set again at 08:21
- **WHEN** `queue switch` runs at 08:22 and at 08:24
- **THEN** the first is refused, and after the second the queue is paused

---
### Requirement: A queue can go on without an answer

When the user set the queue to go on, a LaunchAgent SHALL start one look every 2 minutes, which ends by itself. It SHALL switch only when the account in use reached 99%, or the percentage that the user set, and only to an offered account below that percentage. 100% SHALL mean that the limit was really reached: the account shows at least 99%, and Claude Code logged the error of a request that this limit stopped. In the last hour before the 7-day reset of the account in use, its 7-day usage SHALL be a reason only when the limit was really reached. The LaunchAgent SHALL exist only while the queue goes on. A failed switch SHALL be tried again after 1, 2, 5 and then every 10 minutes.

#### Scenario: Limit at night

- **WHEN** the account in use reaches 99% and nobody answers
- **THEN** the next look takes the next account and tells the sessions

##### Example: At 99 percent

- **GIVEN** the queue goes on, a is at 99%, b is full and c is at 10%
- **WHEN** a background look runs
- **THEN** c is in use

##### Example: Below 99 percent nothing is switched

- **GIVEN** the queue goes on, a is at 97%, and b expires within 1 day
- **WHEN** a background look runs
- **THEN** a stays in use

#### Scenario: The real limit

- **WHEN** the account in use may be used up, by the rule 100% or in the last hour before its reset
- **THEN** it is left only after a request was stopped by its limit

##### Example: The last hour needs a stopped request

- **GIVEN** the queue goes on, and a shows 100% and resets in 50 minutes
- **WHEN** a background look runs before and after Claude Code logged that the weekly limit of a stopped a request
- **THEN** only the second one switches

#### Scenario: A queue that waits

- **WHEN** the queue does not go on without an answer, has ended, or was removed
- **THEN** nothing of the queue is registered with launchd

##### Example: Registered only while it goes on

- **GIVEN** a queue that waits
- **WHEN** it is set to go on, and then to wait again
- **THEN** the LaunchAgent exists only in between

#### Scenario: Switches that fail

- **WHEN** cswap cannot switch
- **THEN** the next attempts wait longer each time

##### Example: One, two, five, ten

- **GIVEN** the queue goes on and every switch fails
- **WHEN** a background look runs every minute for half an hour
- **THEN** attempts come at the minutes 0, 1, 3, 8, 18 and 28

---
### Requirement: A switch by hand pauses the queue

When cswap reports another account in use than the queue holds, the queue SHALL pause and ask, and SHALL NOT switch back. When cswap reports none, nothing SHALL change.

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

---
### Requirement: The user changes the queue at any time

`queue` SHALL set the order, add, remove and move an account, set the rules, pause, resume and stop, and SHALL print the queue before and after. `--dry-run` SHALL print the same and store nothing. Setting an order for a queue that exists SHALL keep its rules and asked points. An account that is added without a place SHALL go to the place that its reset gives. There SHALL be one queue at a time. A queue set with `--once` SHALL drop an account when it is left, SHALL end at its last account, and SHALL end where another queue would pause.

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
- **THEN** setting that order ends the question

##### Example: The proposed order is set

- **GIVEN** the queue asked for the order c, a, b
- **WHEN** `queue set c a b` runs
- **THEN** the list is c, a, b, and no question is open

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

---
### Requirement: Showing the queue is always possible

`queue show` SHALL print the accounts in order, each with its number in cswap unless its shown name has it already, which one is in use, what is left, the reset in local time, the next account, an open question, whether the queue is paused and why, the rules and the last switches. It SHALL say when the usage was read. Usage that is stored and at most 5 minutes old SHALL be shown without reading cswap. Older usage SHALL be read again once. When that fails, the stored usage SHALL be shown with its time and the reason, and the exit code SHALL still be 0. Without a queue, it SHALL say so and how to set one.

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

---
### Requirement: One file holds the queue

The queue SHALL be stored in `.cswap/queue.json` in the Claude config folder, which `CLAUDE_CONFIG_DIR` moves. The folder SHALL be created with the first queue. Only the user of the Mac SHALL be able to read it. Writing SHALL be atomic and guarded by a lock.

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

A `queue.json` that cannot be read, or that a newer version wrote, SHALL NOT be changed and SHALL NOT lead to a switch. The user SHALL be told once. `queue stop` SHALL set the file aside under another name.

#### Scenario: A broken file

- **WHEN** the file is cut off and several sessions reach a break
- **THEN** one of them shows the message, and the file stays as it is

##### Example: Told once

- **GIVEN** a `queue.json` that is cut off
- **WHEN** three breaks follow
- **THEN** the first one shows the message, and the content of the file is the same
