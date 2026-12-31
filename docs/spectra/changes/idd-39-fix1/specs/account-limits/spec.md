## MODIFIED Requirements

### Requirement: An account can be skipped for one round

The user SHALL be able to skip an account of the queue. Until its weekly reset it SHALL NOT be offered and SHALL NOT be a reason for a question. A reset that cswap reports wrongly for a moment SHALL NOT end it, whatever the user changes for another account in that moment. It SHALL keep its place and its limits, and SHALL come back by itself after the reset. The account in use SHALL NOT be skipped, nor one for which cswap reports no weekly reset. When the user names a skipped account for a switch, the switch SHALL be made, and its limit SHALL hold while it is in use. A limit that is set for a skipped account SHALL NOT end the skip. Removing its limit for this week SHALL end the skip.

#### Scenario: Skipped until the reset

- **WHEN** an account is skipped
- **THEN** it is passed over until its weekly reset, also when its quota expires

##### Example: Back after the reset

- **GIVEN** a, b and c, where b resets in 20 hours, and b is skipped
- **WHEN** a break comes now, and the queue looks again after the reset of b
- **THEN** nothing is asked about b and the next account is c, and then b is offered at the end of the list

##### Example: A wrong reset for a moment

- **GIVEN** a queue that goes on, b skipped, and a cswap that reports the reset of b 2 hours later for one read
- **WHEN** the user changes a percentage of the queue in that moment, the right reset is there again, and a reaches 99%
- **THEN** c is in use, and not b

#### Scenario: The account in use

- **WHEN** the user skips the account in use
- **THEN** it is refused, and the answer says to switch first

##### Example: a is in use

- **GIVEN** a queue where a is in use
- **WHEN** a is skipped
- **THEN** nothing is stored

#### Scenario: The user names it

- **WHEN** the user agrees to a switch to a skipped account
- **THEN** it is made, and nothing is asked at once

##### Example: Taken all the same

- **GIVEN** b at 40%, skipped
- **WHEN** the user switches to b, and a break comes 11 minutes later
- **THEN** b is in use, and nothing is asked

##### Example: A limit for the week it is skipped in

- **GIVEN** b, skipped
- **WHEN** b gets a limit of 60% for this week
- **THEN** b is still skipped, and its limit is 60%

---
### Requirement: The last change can be taken back

`undo` SHALL bring back the order, the rules and the limits from before the last change that the user made to the queue or to a limit, and the state when that change was `pause`, `resume` or `stop`. It SHALL NOT switch an account, and SHALL keep what was read since then. An account whose week has reset since then SHALL stay at the end. A second `undo` SHALL bring the change back. A change that the queue made by itself is not one of these. When the account in use was not in the queue before that change, when a version without limits has changed the queue since then, or when less than two accounts would be left, `undo` SHALL be refused. It SHALL NOT bring back a switch in advance (`switch-at`), nor a change from before one was set up, and after a queue has ended by itself it SHALL take back only a limit or a skip. The question about a new order SHALL stay when the order does. A change SHALL NOT fail because only what `undo` needs cannot be written, unless it is one of a limit; the answer SHALL say so then. After `stop`, a queue that a version without limits has set and ended again leaves nothing to notice, so this case is not covered. A dry run, a change that was refused, and one that sets what is there already SHALL leave nothing to take back, also when the week of a limit has ended since. When the program was stopped before the change reached the queue, `undo` SHALL take back the limits and leave the queue as it is. A `switch-at` in the background SHALL end what can be taken back only when it was registered or made its switch at once, and its answer SHALL say so when that cannot be stored. When `undo` brings back a queue that goes round once, the report of its end SHALL go.

#### Scenario: An order is taken back

- **WHEN** the user takes back a new order
- **THEN** the old order is there, with the usage that was read last

##### Example: Moved and back

- **GIVEN** a, b, c, and c was moved to place 2
- **WHEN** `undo` runs, and then again
- **THEN** the order is a, b, c, and then a, c, b, and cswap got no `switch`

##### Example: A reset in between

- **GIVEN** a, b, c, and the queue was set to ask at 70% before b had its weekly reset and went to the end
- **WHEN** `undo` runs
- **THEN** the order is a, c, b, and it asks at 80%

##### Example: A reset before its time

- **GIVEN** a, b, c, the queue was set to ask at 70%, and then cswap reported an earlier reset for b, which came
- **WHEN** `undo` runs
- **THEN** b stays at the end

##### Example: The question about a new order stays

- **GIVEN** a limit for b, and then an extra reset of b, after which the queue asks about the order
- **WHEN** `undo` runs
- **THEN** the question about the order is still there

##### Example: A stop between the two files

- **GIVEN** the order a, c, b, and a program that was stopped while it removed c, after `limits.json` and before `queue.json`
- **WHEN** `undo` runs
- **THEN** the order is a, c, b

#### Scenario: A limit is taken back

- **WHEN** the last change was a limit or a skip
- **THEN** the limits from before are there

##### Example: The limit from before

- **GIVEN** b with a limit of 85%, changed to 60%, without a queue
- **WHEN** `undo` runs
- **THEN** b has a limit of 85%

##### Example: The same limit again

- **GIVEN** a with a limit of 85%, and then b with one of 60%
- **WHEN** a gets 85% again, and `undo` runs
- **THEN** the limit of b is gone, and that of a is there

#### Scenario: The queue was stopped

- **WHEN** the last change was `stop`
- **THEN** the queue is there again

##### Example: Stopped and back

- **GIVEN** a queue of a, b and c that was stopped
- **WHEN** `undo` runs
- **THEN** the queue of a, b and c is running

##### Example: Another account is in use

- **GIVEN** a queue of a, b and c that was stopped, and then someone switched to b with cswap
- **WHEN** `undo` runs
- **THEN** the queue is there and paused, because the account was changed by hand

##### Example: The report of its end

- **GIVEN** a queue of a, b and c that goes round once and was stopped, and then the weekly reset of b
- **WHEN** `undo` runs
- **THEN** the order is a, c, b, and no report waits

##### Example: launchd refused a switch in advance

- **GIVEN** a queue that was stopped, and a `switch-at` that launchd refused after that
- **WHEN** `undo` runs
- **THEN** the queue of a, b and c is there again

##### Example: A switch in advance that was not made

- **GIVEN** a queue that was stopped, and a `switch-at` after that which ended at once, because c is in use or b is full
- **WHEN** a is in use again, and `undo` runs
- **THEN** the queue of a, b and c is there again

#### Scenario: It cannot be taken back

- **WHEN** there was no change, or the account in use was not in the queue then
- **THEN** the answer says so, and nothing is stored

##### Example: The new account is in use

- **GIVEN** a and b, c was added, and the user switched to c
- **WHEN** `undo` runs
- **THEN** it is refused and names c

##### Example: A cancelled switch stays cancelled

- **GIVEN** a switch from a to b that waits, a limit for c after that, and `switch-at --cancel`
- **WHEN** `undo` runs, and a reaches the percentage
- **THEN** the limit is gone, and nothing is switched

##### Example: Changed by an older version

- **GIVEN** a queue that was set to go on and then to wait, and that version 0.8.0 stopped or changed after that
- **WHEN** `undo` runs
- **THEN** it is refused, and no queue goes on

##### Example: A switch in advance that was made at once

- **GIVEN** a queue that was stopped, and a `switch-at` after that whose switch was due and made at once
- **WHEN** `undo` runs
- **THEN** the answer says that there is no change to take back

#### Scenario: What undo needs cannot be written

- **WHEN** `limits.json` cannot be written
- **THEN** `stop` and `pause` are carried out all the same

##### Example: Stop and pause all the same

- **GIVEN** a queue that goes on, and a `limits.json` that cannot be replaced
- **WHEN** `stop` or `pause` runs, and a reaches 99%
- **THEN** nothing is switched, and the answer says that this change cannot be taken back

##### Example: A switch in advance since then

- **GIVEN** a queue that went on and was stopped, and a switch from a to b after that, which was cancelled or stopped
- **WHEN** `undo` runs
- **THEN** the answer says that there is no change to take back, and no queue goes on

##### Example: A switch in advance that cannot note it

- **GIVEN** a queue that was stopped, and a `limits.json` that cannot be replaced
- **WHEN** a `switch-at` is registered, or makes its switch at once
- **THEN** its answer says that `queue undo` can still bring back what was there before

---
### Requirement: The user hears when no other account is offered

When the account in use has reached a limit of its own below 100% and no other account is offered, the user SHALL be told once for this limit: what was used, and why each of the others is not offered. It is no question, and the question SHALL still come when an account is offered again. After a change that moves this limit, the user SHALL be told again. The text SHALL name the accounts that `queue switch` takes all the same, or none. After a rate limit, cswap's own choice SHALL NOT be proposed when an account of the running queue is not offered because of a skip or a limit of its own, and in every other state, also without a queue, when that choice is such an account, or when this cannot be known: `limits.json` cannot be read, or the user has a limit or a skip for that address and the accounts cannot be read. Claude SHALL be told the limit or the skip as the reason, and not another obstacle of the account. Claude SHALL be told that instead, without a notification.

#### Scenario: No other account is offered

- **WHEN** the account in use is at its limit, and the others are skipped or at theirs
- **THEN** the user hears it once

##### Example: Said once, and asked later

- **GIVEN** a with a limit of 60%, b at 40% with a limit of 40%, and c skipped
- **WHEN** a break comes at 61%, one at 70%, and one after the limit of b was removed
- **THEN** the first shows one line with the reasons for b and c, the second nothing, and the third asks about b

##### Example: A rate limit

- **GIVEN** a queue of a and b, and b skipped
- **WHEN** a limit stops a session of a
- **THEN** Claude is told that b is skipped, and gets no `cswap switch` to b

##### Example: Raised and lowered again

- **GIVEN** the same with a at 61%, after the line was shown
- **WHEN** the limit of a is set to 85% and then to 60% again, and a break comes
- **THEN** the line comes once more

##### Example: Only what can be named

- **GIVEN** the same, with c at 20%
- **WHEN** a break comes, and then the queue goes on, and a limit stops a session, at first with c at 20% and then at 100%
- **THEN** the line names b and c, Claude is told that c can be named, and then none

##### Example: A rate limit while the queue does not run

- **GIVEN** b skipped, c with a limit of 60%, and a queue that was paused, stopped, or left by a switch by hand
- **WHEN** a limit stops a session, and cswap would take b, or c at 20%, or c at 60%
- **THEN** b is not proposed, c is at 20% and not at 60%, and Claude is told why
