## MODIFIED Requirements

### Requirement: The time to the next look follows the distance

The time from one read of cswap to the next SHALL depend on how far the account in use is from the next percentage that matters: 10 minutes when that is more than 15 points away, 2 minutes from 15 points on, and 1 minute from 5 points on. This holds for the hooks at a break and for the looks in the background. The percentages that matter are those of the week at which the queue still asks, the one at which a queue that goes on leaves the account until it has left it, and the same for its 5-hour window when that resets in more than 1 hour. A limit of the account counts for its week. In the last hour before the weekly reset only the percentage at which the account is left then counts for the week, and the one that the account has of its own for that hour, also when the queue only asks. When the usage of the account in use is not known, the time SHALL be 2 minutes. An interval that the user named for a `switch-at` SHALL hold instead: launchd keeps to it, and each of its looks reads.

A look in the background that is not due SHALL end without a read, unless a switch has an open result or the end time of a `switch-at` has come. Only such a look switches without an answer. So when the stored usage has reached the percentage at which the account is left, a look SHALL be due 1 minute after the last one in the background, whoever else has read cswap meanwhile. A switch that has failed SHALL NOT make looks more frequent than that.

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

##### Example: Others read all the time

- **GIVEN** a registered switch at 95%, without an interval and with one of an hour, and someone who reads cswap half a minute before each look
- **WHEN** the account is at 97%
- **THEN** the switch is made

##### Example: After a failed switch

- **GIVEN** a queue that goes on and whose switch has failed because of the 5 hours
- **WHEN** the 5 hours have reset and the week is at 30%
- **THEN** cswap is read every 10 minutes

---
### Requirement: A look in the background holds up nobody

A look in the background SHALL read cswap without the lock of the queue, with 30 seconds for each read, also for the one after its own switch, so that a command of the user does not wait for it. When the queue has changed until the read is done, the look SHALL change nothing. Before it switches, it SHALL read the accounts again with the lock, and decide by that.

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

##### Example: A switch of the user meanwhile

- **GIVEN** a queue that goes on with a at 90%
- **WHEN** the user switches to c with the queue during the read of a look
- **THEN** the queue goes on with c, and does not say that someone switched by hand

---
### Requirement: Frequent switching is prevented

The program SHALL refuse a switch within 3 minutes of the last one. The time counts from the moment at which cswap reported the switch, or, without such a report, at which the new account was seen in use. A switch of which it is not known whether it worked SHALL count from its start. Each of them SHALL have a line of its own in the history, which a later attempt neither replaces nor removes. After the third switch within 1 hour, the queue SHALL pause and ask, and say how often cswap was told to switch. When nobody knows the result of the third one, it SHALL do so 2 minutes after its start, also when the account from before is in use. `queue resume` SHALL NOT forget these switches: until the hour is over, the queue pauses again after each further one. Both SHALL also count the switches that an earlier queue or a `switch-at` made, also after `queue stop`, because they are what gets accounts flagged.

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
