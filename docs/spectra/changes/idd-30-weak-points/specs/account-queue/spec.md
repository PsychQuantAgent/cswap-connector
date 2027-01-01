## MODIFIED Requirements

### Requirement: Frequent switching is prevented

The program SHALL refuse a switch within 3 minutes of the last one. The time counts from the moment at which cswap reported the switch, or, without such a report, at which the new account was seen in use. A switch of which it is not known whether it worked SHALL count from its start. Each of them SHALL have a line of its own in the history, which a later attempt neither replaces nor removes. After the third switch within 1 hour, the queue SHALL pause and ask. When nobody knows the result of the third one, it SHALL do so 2 minutes after its start, also when the account from before is in use. `queue resume` SHALL NOT forget these switches: until the hour is over, the queue pauses again after each further one. Both SHALL also count the switches that an earlier queue or a `switch-at` made, also after `queue stop`, because they are what gets accounts flagged.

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

---
### Requirement: The queue asks for a reason and once

The queue SHALL ask when the account in use reached one of three points of its 7-day window: 80%, or the percentage that the user set to ask at; 95%; and 98%, or the percentage at which the queue leaves an account. Points that are the same SHALL count as one, and their order SHALL be that of the percentages. A point above the percentage at which the queue leaves an account SHALL NOT be asked about, so 80% and 95% mean nothing when that is lower. At 100% there SHALL be no question, because it means the limit itself. A queue that goes on without an answer SHALL NOT ask at the percentage at which it leaves an account, because it switches there. In the last hour before the 7-day reset of the account in use, its 7-day usage SHALL NOT be a reason, unless the account has a limit of its own for that hour (capability `account-limits`). The queue SHALL ask once at 95% of the 5-hour window, when that resets in more than 1 hour. It SHALL also ask when an offered account has quota that expires before that of the account in use, once each at 2 days, 1 day and 12 hours before its reset. That question SHALL offer this account, also when another one is next. When several points have passed, also for different reasons or accounts, one question SHALL be asked. It covers all of them, and none of them is asked again. Each point SHALL count once on the whole Mac for each window. When the queue has switched away from an account, with or without an answer, the points before the reset of that account that have passed SHALL count as asked, because the user or the queue has just left it, also when the user has switched on by hand before the queue saw it. The later ones SHALL still come once each. A reset SHALL NOT be a reason. Without an offered account the queue SHALL NOT ask, and the point SHALL stay open.

#### Scenario: The percentage is reached

- **WHEN** the account in use reaches the percentage at which the queue asks
- **THEN** one question is asked, and the next one comes at the next point

##### Example: Asked at 80, 95 and 98

- **GIVEN** a is in use and b is offered
- **WHEN** a is at 79%, 81%, 90%, 96%, 97.5%, 98%, 99% and 100% in eight looks
- **THEN** questions come at 81%, at 96% and at 98%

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

#### Scenario: Points that coincide or are out of order

- **WHEN** the user sets the percentages so that two are the same, or one is above another
- **THEN** each different point up to the percentage at which the queue leaves an account gives one question

##### Example: Each once, in rising order

- **GIVEN** a queue that waits, with 80 and 98
- **WHEN** it is set to ask at 97, 95 or 98, or to leave at 90, 95, 60, 99.5 or 100
- **THEN** it asks at 95, 97 and 98; at 95 and 98; at 95 and 98; at 80 and 90; at 80 and 95; at 60; at 80, 95 and 99.5; and at 80 and 95

#### Scenario: A queue that goes on does not ask where it switches

- **WHEN** the queue goes on without an answer
- **THEN** the last question comes before the percentage at which it switches

##### Example: 80 and 95 only

- **GIVEN** a queue that goes on and leaves an account at 98%, 100%, 95% or 60%
- **WHEN** the account in use goes from 39% to 100%
- **THEN** it asks at 80 and 95; at 80 and 95; at 80; and not at all

#### Scenario: Several points passed between two breaks

- **WHEN** the usage rises past several points before the next break
- **THEN** one question is asked

##### Example: One question from 79 to 98

- **GIVEN** a at 79% at the last look
- **WHEN** a is at 98% at the next one and stays there
- **THEN** one question is asked, and no other

#### Scenario: The account that was left

- **WHEN** the queue has switched away from an account that resets before the new one
- **THEN** there is no question to go back for a point that had passed then, and one for each later point

##### Example: No question to go back

- **GIVEN** a at 80% that resets in 40 hours, b that resets in 5 days, and a yes to b
- **WHEN** looks follow one minute later, and 24 and 12 hours before the reset of a
- **THEN** the first asks nothing, and the other two ask about a once each

##### Example: Without an answer too

- **GIVEN** a queue that goes on, and a that resets in 40 hours, with 70% of its week and 98% of its 5 hours used
- **WHEN** the queue has switched to b by itself, and the 5 hours of a are over at a later look
- **THEN** nothing is asked

#### Scenario: An account that was just left

- **WHEN** the queue has switched away from an account
- **THEN** it is not asked about for the points that have passed

##### Example: Switched on by hand

- **GIVEN** a that expires in 20 hours, `queue switch b` that cswap reported as done, and a list that could not be read after it
- **WHEN** the user switches to c by hand, the queue is resumed, and a break comes
- **THEN** nothing is asked about a
