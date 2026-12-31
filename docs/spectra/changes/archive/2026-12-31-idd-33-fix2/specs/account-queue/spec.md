## MODIFIED Requirements

### Requirement: The queue asks for a reason and once

The queue SHALL ask when the account in use reached one of three points of its 7-day window: 80%, or the percentage that the user set to ask at; 95%; and 98%, or the percentage at which the queue leaves an account. Points that are the same SHALL count as one, and their order SHALL be that of the percentages. A point above the percentage at which the queue leaves an account SHALL NOT be asked about, so 80% and 95% mean nothing when that is lower. At 100% there SHALL be no question, because it means the limit itself. A queue that goes on without an answer SHALL NOT ask at the percentage at which it leaves an account, because it switches there. In the last hour before the 7-day reset of the account in use, its 7-day usage SHALL NOT be a reason, unless the account has a limit of its own for that hour (capability `account-limits`). The queue SHALL ask once at 95% of the 5-hour window, when that resets in more than 1 hour. It SHALL also ask when an offered account has quota that expires before that of the account in use, once each at 2 days, 1 day and 12 hours before its reset. That question SHALL offer this account, also when another one is next. When several points have passed, also for different reasons or accounts, one question SHALL be asked. It covers all of them, and none of them is asked again. Each point SHALL count once on the whole Mac for each window. When the queue has switched away from an account, with or without an answer, the points before the reset of that account that have passed SHALL count as asked, because the user or the queue has just left it. The later ones SHALL still come once each. A reset SHALL NOT be a reason. Without an offered account the queue SHALL NOT ask, and the point SHALL stay open.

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

---
### Requirement: A queue can go on without an answer

When the user set the queue to go on, a LaunchAgent SHALL start one look every 2 minutes, which ends by itself. It SHALL switch only when the account in use reached 98%, or the percentage that the user set, and only to an offered account below that percentage. 100% SHALL mean that the limit was really reached: the account shows at least 99%, and Claude Code logged the error of a request that this limit stopped. In the last hour before the 7-day reset of the account in use, its 7-day usage SHALL be a reason only when the limit was really reached, or a limit that the account has of its own for that hour (capability `account-limits`). When cswap cannot be read again after the logs were searched, this look SHALL NOT switch. The LaunchAgent SHALL exist only while the queue goes on. There is one for all Claude config folders of a user, so one that belongs to another folder SHALL NOT be used, changed or removed, and going on SHALL be refused with that reason. A failed switch SHALL be tried again after 1, 2, 5 and then every 10 minutes.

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
