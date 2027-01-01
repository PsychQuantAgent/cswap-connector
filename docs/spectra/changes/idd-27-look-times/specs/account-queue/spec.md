## MODIFIED Requirements

### Requirement: An ordinary end of an answer costs almost nothing

Without a queue, or before the next look is due, the `Stop` hook SHALL start no program. The hooks of all sessions together SHALL read cswap at most once in the time that fits the distance ("The time to the next look follows the distance"), also when a question is due, and at most once in 10 minutes while cswap fails, also when a background look runs in between. A question that is due is asked from the usage that is stored, as long as that is at most 10 minutes old. There is one exception: when it is not known whether a switch worked, the next look SHALL be due at once, once for each switch.

#### Scenario: Nothing is due

- **WHEN** a session ends its answer without a queue, or before the next look is due
- **THEN** the wrapper ends after a few file tests

##### Example: No program on the path

- **GIVEN** a `PATH` without any program
- **WHEN** the wrapper runs `queue-ask` without `next-look`, and with one in the future
- **THEN** it exits 0 both times without starting the plugin's program

##### Example: A question that another read made due

- **GIVEN** `queue show` has just read that a is at 81%, and cswap does not answer any more
- **WHEN** the hook runs at a break
- **THEN** it asks, and cswap is not read

#### Scenario: cswap fails while a question is due

- **WHEN** cswap cannot be read, and the stored usage would be a reason to ask
- **THEN** the hooks still wait 10 minutes between two reads

##### Example: Half an hour of breaks

- **GIVEN** a queue that goes on with a at 81%, and a cswap that does not answer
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
### Requirement: The question comes at a break

The `Stop` hook SHALL ask only when its input has both `background_tasks` and `session_crons` and both are empty. It SHALL read cswap only at such a break, and only when the next look is due ("The time to the next look follows the distance"). It SHALL NOT switch and SHALL NOT start anything that switches. In a session of `claude -p` or of the SDK nothing SHALL be shown, because nobody reads it there and the question would be used up.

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
### Requirement: A queue can go on without an answer

When the user set the queue to go on, a LaunchAgent SHALL start one look every minute, which ends by itself, and at once when it is not due ("The time to the next look follows the distance"). It SHALL switch only when the account in use reached 98%, or the percentage that the user set, and only to an offered account below that percentage. 100% SHALL mean that the limit was really reached: the account shows at least 99%, and Claude Code logged the error of a request that this limit stopped. In the last hour before the 7-day reset of the account in use, its 7-day usage SHALL be a reason only when the limit was really reached, or a limit that the account has of its own for that hour (capability `account-limits`). When cswap cannot be read again after the logs were searched, this look SHALL NOT switch. The LaunchAgent SHALL exist only while the queue goes on. There is one for all Claude config folders of a user, so one that belongs to another folder SHALL NOT be used, changed or removed, and going on SHALL be refused with that reason. A failed switch SHALL be tried again after 1, 2, 5 and then every 10 minutes.

#### Scenario: Limit at night

- **WHEN** the account in use reaches 98% and nobody answers
- **THEN** the next look takes the next account and tells the sessions

##### Example: At 98 percent

- **GIVEN** the queue goes on, a is at 98%, b is full and c is at 10%
- **WHEN** a background look runs
- **THEN** c is in use

##### Example: Below 98 percent nothing is switched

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

##### Example: The accounts cannot be read again

- **GIVEN** a queue with the rule 100%, a at 100%, and a request of a that was stopped by its limit
- **WHEN** cswap answers before the logs are searched and not after it, and answers again 2 minutes later
- **THEN** the first look switches nothing, and the second one switches to b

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

#### Scenario: A queue in another config folder

- **WHEN** a queue in another Claude config folder goes on without an answer
- **THEN** this queue cannot go on without an answer, and nothing here touches the job of the other one

##### Example: Neither used nor removed

- **GIVEN** a LaunchAgent for the config folder `/other`
- **WHEN** `queue rules --go-on`, `queue pause`, `queue stop`, `switch-at --cancel` and a session start run here
- **THEN** the first is refused and names `/other`, and the LaunchAgent is the same after all of them

---
## ADDED Requirements

### Requirement: The time to the next look follows the distance

The time from one read of cswap to the next SHALL depend on how far the account in use is from the next percentage that matters: 10 minutes when that is more than 15 points away, 2 minutes from 15 points on, and 1 minute from 5 points on. This holds for the hooks at a break and for the looks in the background. The percentages that matter are those of the week at which the queue still asks, the one at which a queue that goes on leaves the account until it has left it, and the same for its 5-hour window when that resets in more than 1 hour. A limit of the account counts for its week. In the last hour before the weekly reset only the percentage at which the account is left then counts for the week. When the usage of the account in use is not known, the time SHALL be 2 minutes. An interval that the user named for a `switch-at` SHALL hold instead.

A look in the background that is not due SHALL end without a read, unless a switch has an open result or the end time of a `switch-at` has come.

#### Scenario: The distance to the next percentage

- **WHEN** the account in use comes near a percentage that matters
- **THEN** cswap is read more often

##### Example: Three steps

- **GIVEN** a queue that asks at 80%, 95% and 98%
- **WHEN** the account in use is at 64.9%, 65%, 75%, 80%, 90% and 98%
- **THEN** the times are 10, 2, 1, 2, 1 and 10 minutes

##### Example: What counts

- **GIVEN** a queue that goes on with the account at 99%, one with a limit of 53% at 50%, one at 92% of 5 hours that reset in 3 hours and in 30 minutes, and one in its last hour
- **WHEN** the time to the next look is worked out
- **THEN** it is 1 minute for the first three, and 10 minutes for the 5 hours that reset soon and for the last hour at 79%

##### Example: Breaks

- **GIVEN** a queue, and a break every minute
- **WHEN** the account in use is at 50%, after 20 minutes at 68%, and after 30 minutes at 77%
- **THEN** cswap is read every 10 minutes, then every 2, and then every minute

##### Example: In the background

- **GIVEN** a queue that goes on, whose look launchd starts every minute, sometimes 2 seconds early
- **WHEN** the account in use is at 50%, after 10 minutes at 84%, and after 20 minutes at 94%
- **THEN** cswap is read every 10 minutes, then every 2, and then every minute

---
### Requirement: A look in the background holds up nobody

A look in the background SHALL read cswap without the lock of the queue, with 30 seconds for the read, so that a command of the user does not wait for it. When the queue has changed until the read is done, the look SHALL change nothing. Before it switches, it SHALL read the accounts again with the lock, and decide by that.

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
