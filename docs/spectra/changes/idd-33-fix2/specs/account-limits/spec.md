## ADDED Requirements

### Requirement: The user hears when no other account is offered

When the account in use has reached a limit of its own below 100% and no other account is offered, the user SHALL be told once for this limit: what was used, and why each of the others is not offered. It is no question, and the question SHALL still come when an account is offered again. After a rate limit, cswap's own choice SHALL NOT be proposed when an account of the queue is not offered because of a skip or a limit of its own. Claude SHALL be told that instead, without a notification.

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

## MODIFIED Requirements

### Requirement: The last change can be taken back

`undo` SHALL bring back the order, the rules and the limits from before the last change that the user made to the queue or to a limit, and the state when that change was `pause`, `resume` or `stop`. It SHALL NOT switch an account, and SHALL keep what was read since then. An account whose week has reset since then SHALL stay at the end. A second `undo` SHALL bring the change back. A change that the queue made by itself is not one of these. When the account in use was not in the queue before that change, when a version without limits has changed the queue since then, or when less than two accounts would be left, `undo` SHALL be refused. It SHALL NOT bring back a switch in advance (`switch-at`), nor a change from before one was set up, and after a queue has ended by itself it SHALL take back only a limit or a skip. The question about a new order SHALL stay when the order does. A change SHALL NOT fail because only what `undo` needs cannot be written, unless it is one of a limit; the answer SHALL say so then. After `stop`, a queue that a version without limits has set and ended again leaves nothing to notice, so this case is not covered. A dry run and a change that was refused SHALL leave nothing to take back.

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

#### Scenario: A limit is taken back

- **WHEN** the last change was a limit or a skip
- **THEN** the limits from before are there

##### Example: The limit from before

- **GIVEN** b with a limit of 85%, changed to 60%, without a queue
- **WHEN** `undo` runs
- **THEN** b has a limit of 85%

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


---
### Requirement: The limits outlive the queue

The limits SHALL be stored in `limits.json` beside `queue.json`, readable only for the user, and SHALL stay when the queue ends. A limit SHALL be possible without a queue. When the file cannot be read, nothing SHALL be switched by the queue or by `switch-at`, `switch-at --cancel` SHALL still work, and `queue stop` SHALL end the queue first and then set the file aside. A queue that has a limit for one of its accounts SHALL be stored so that a version without limits neither uses it nor keeps other sessions from asking. A switch in advance SHALL stay readable for such a version, so that it can cancel it, and a background job of such a version SHALL be replaced as soon as a limit counts for what it does. After a queue has ended, names, numbers and resets SHALL come from cswap and not from that queue.

#### Scenario: The queue ends

- **WHEN** a queue is stopped and another one is set
- **THEN** the limits are the same

##### Example: Kept over a stop

- **GIVEN** a with a limit of 85% in a queue
- **WHEN** the queue is stopped, shown, and set again
- **THEN** the text without a queue names the limit, and the new queue has it

#### Scenario: A broken file

- **WHEN** `limits.json` cannot be read
- **THEN** the queue is paused until the user stops it

##### Example: Set aside

- **GIVEN** a queue that goes on, a at 99%, and a `limits.json` with half a text
- **WHEN** a background look runs, and then `queue stop`
- **THEN** nothing is switched, both files are changed only by `stop`, and the broken one has a new name

##### Example: A switch in advance can be cancelled

- **GIVEN** a switch from a to b that waits, and a `limits.json` with half a text
- **WHEN** `switch-at --cancel` runs, and the file is whole again
- **THEN** nothing is switched

##### Example: launchd does not answer

- **GIVEN** a queue that goes on with a limit, a broken `limits.json`, and a launchd that does not end the job
- **WHEN** `queue stop` runs
- **THEN** there is no queue, and nothing is switched

#### Scenario: The queue has ended

- **WHEN** a queue that goes round once has ended
- **THEN** limits can be set and taken back as without a queue

##### Example: A limit for this week after it

- **GIVEN** a queue that ended 20 days ago, and other numbers in cswap since then
- **WHEN** account 1 gets a limit for this week
- **THEN** it is stored for the account that has number 1 now

##### Example: Shown after it

- **GIVEN** a queue that went round once and has ended
- **WHEN** c gets a limit of 85%, and the queue is shown
- **THEN** both answers name c and 85%

##### Example: Its limit is taken back

- **GIVEN** a queue that goes round once, a limit for b, and the end of the queue with b in use
- **WHEN** `undo` runs
- **THEN** b has no limit

#### Scenario: A version without limits

- **WHEN** one of the accounts of the queue has a limit
- **THEN** the file has a newer format

##### Example: Format 2 and back

- **GIVEN** a queue
- **WHEN** a limit is set for b and removed again
- **THEN** `queue.json` has format 2 and then format 1

##### Example: Its own time of the next look

- **GIVEN** a queue with a limit for b
- **WHEN** a session of version 0.8.0 ends an answer
- **THEN** it finds no time of a next look, and the sessions of this version still ask

##### Example: Its background job

- **GIVEN** a switch from a to b at 95% that version 0.8.0 set up in the background
- **WHEN** b gets a limit of 45%, b is at 46%, and a reaches 96%
- **THEN** the job runs the newer program, and nothing is switched

##### Example: A switch in advance stays readable

- **GIVEN** a limit for b
- **WHEN** a switch from a to b is set up in advance
- **THEN** the file has format 1

---
### Requirement: What is shown names the limit

`queue show` and `cswap_queue` SHALL show for each account with a limit the step that holds now, when it rises and to what, and whether it is for this week only. A skipped account SHALL be shown with the end of the skip. Limits of accounts that have no line of their own SHALL be named below, also when there is no queue or it has ended.

#### Scenario: A queue with limits

- **WHEN** the queue is shown
- **THEN** each account with a limit has it in its line

##### Example: Now and later

- **GIVEN** b at 40% with a limit of 85% and 95% on the last day, and c skipped
- **WHEN** the queue is shown as text and as JSON
- **THEN** the line of b has "limit 85%" and "95% from" with the time, that of c "skipped until" with the time, and the JSON has the same facts
