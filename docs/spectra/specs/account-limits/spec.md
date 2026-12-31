# account-limits Specification

## Purpose

How far each account may be used, how an account is left out for one round, and how the last change is taken back.

### Words used here

- **limit**: a percentage of the 7-day window of one account. It has three steps: the usual one, one for the last 24 hours before the weekly reset, and one for the last hour. 100% means that the limit of the account was really reached, as for the queue.
- **leaving percentage**: the one of the queue, `leaveAt`, for accounts without a limit of their own.
- a, b and c are accounts of a queue in this order. a is in use and has no limit, unless the example says something else.

## Requirements

### Requirement: An account can have a limit of its own

The user SHALL be able to give an account a limit from 10% to 99.9%, or 100%. Without a step for the last 24 hours, the usual one SHALL hold there; without one for the last hour, the account may be used up in it. A later step SHALL NOT be lower than an earlier one. For this account the step that holds now SHALL take the place of the leaving percentage for the 7-day window, wherever a requirement names that percentage. For the 5-hour window the leaving percentage SHALL stay. When the end of the 7-day window is not known, the usual step SHALL hold. When a change of the user makes this percentage lower for the account in use, and the queue has asked at a higher one already, it SHALL ask again. An account without a limit SHALL be treated as before.

#### Scenario: The queue asks at the limit

- **WHEN** the account in use has a limit below 95%
- **THEN** the queue asks there for the last time, and not at 95% or at the leaving percentage

##### Example: Asked at 80 and 85

- **GIVEN** a has a limit of 85%
- **WHEN** a is at 79%, 81%, 86%, 96% and 99% in five looks
- **THEN** questions come at 81% and at 86%, and the second one names the limit

#### Scenario: The limit becomes lower

- **WHEN** a change lowers the percentage below the last question
- **THEN** the queue asks once more

##### Example: Taken back to 60 percent

- **GIVEN** a with a limit of 60% that was changed to 85%, and a question at 81%
- **WHEN** `undo` runs, and two breaks come
- **THEN** one question comes, and it names 60%

##### Example: The percentage of the queue

- **GIVEN** a without a limit, and a question at 81%
- **WHEN** the leaving percentage is set to 60%, and two breaks come
- **THEN** one question comes

#### Scenario: A queue that goes on

- **WHEN** the account in use reaches its limit in a queue that goes on without an answer
- **THEN** the queue switches there

##### Example: Left at 85 percent

- **GIVEN** a queue that goes on, and a with a limit of 85%
- **WHEN** a is at 84% and then at 85%
- **THEN** nothing is switched at first, and then b is in use

##### Example: Used up although the queue leaves at 98

- **GIVEN** a queue that goes on, and a with a limit of 100%
- **WHEN** a is at 98.5%, and later its limit stops a request
- **THEN** nothing is switched at first, and then b is in use

#### Scenario: The limit rises

- **WHEN** less than 24 hours are left until the weekly reset
- **THEN** the second step holds

##### Example: Until 95 percent on the last day

- **GIVEN** a queue that goes on, and a with a limit of 85% and 95% on the last day, which resets in 23 hours
- **WHEN** a is at 90% and then at 95%
- **THEN** nothing is switched at first, and then b is in use

##### Example: The last hour

- **GIVEN** a queue that goes on, and a at 97%, which resets in 40 minutes
- **WHEN** a has a limit of 85%, and then one of 85% and 96% in the last hour
- **THEN** nothing is switched with the first one, and with the second one b is in use

#### Scenario: The 5-hour window

- **WHEN** an account with a limit has used more than that in its 5 hours
- **THEN** it is not left for that

##### Example: 90 percent of 5 hours

- **GIVEN** a queue that goes on, and a with a limit of 60%, at 20% of its week and 90% of its 5 hours, which reset in 3 hours
- **WHEN** the queue looks, and again with 98% of the 5 hours
- **THEN** nothing is switched at first, and then b is in use

#### Scenario: A limit that is not possible

- **WHEN** a limit is below 10%, between 99.9% and 100%, above 100%, or lower in a later step
- **THEN** it is refused with one sentence, and nothing is stored

##### Example: Refused limits

- **GIVEN** a queue
- **WHEN** 9, 99.95, 101, "85 and 80 on the last day" and "85 and 80 in the last hour" are given
- **THEN** each is refused, and the queue has no limit

---
### Requirement: An account at its limit is offered again when the limit rises

An account that is not in use SHALL NOT be offered at or above its limit, or when less than 10% of its week may still be used below its limit. When the next step holds, it SHALL be offered again from its place in the list. A question about quota that expires SHALL name what may still be used, not only what is left. The user can name such an account all the same, as one at the leaving percentage. A switch in advance (`switch-at`) SHALL keep the percentage that the user named for it, and SHALL NOT take a target that is at its own limit.

#### Scenario: Passed over and offered again

- **WHEN** an account reached its limit, and later less than 24 hours are left until its reset
- **THEN** it is passed over at first and then offered

##### Example: 85 percent, and 95 on the last day

- **GIVEN** b at 85% with a limit of 85% and 95% on the last day, and c
- **WHEN** the queue looks 30 hours before the reset of b, and again 20 hours before it
- **THEN** the next account is c at first, and then b

#### Scenario: Little may be used

- **WHEN** less than 10% may still be used
- **THEN** the account is passed over, and what is shown says why

##### Example: 82 of 90 percent

- **GIVEN** b at 82% with a limit of 90%, and c
- **WHEN** the queue is shown
- **THEN** the next account is c, and b is passed over because less than 10% may still be used

#### Scenario: Quota that has become free expires

- **WHEN** an account has quota again through a higher limit, and it expires before that of the account in use
- **THEN** the queue asks, and names what may be used

##### Example: Ten percent for the last day

- **GIVEN** a that resets in 4 days, and b at 85% with a limit of 85% and 95% on the last day
- **WHEN** a break comes 30 hours before the reset of b, and another one 20 hours before it
- **THEN** nothing is asked at first, and then the question names b and "10% may be used"

#### Scenario: A switch in advance

- **WHEN** the target of `switch-at` is at its own limit
- **THEN** nothing is switched, and the answer says so

##### Example: The target may not be used further

- **GIVEN** a switch from a to b at 95%, a at 96%, and b at 60% with a limit of 60%
- **WHEN** `switch-at` runs, in the terminal and in the background
- **THEN** both end without a switch and name the limit of b

---
### Requirement: A limit can hold for one week

The user SHALL be able to set a limit for this week only. It SHALL take the place of the lasting one until the weekly reset of the account, and then end by itself. An extra reset SHALL end it too. When the time of the weekly reset is not known, it SHALL be refused. Removing the limit for this week SHALL bring back the lasting one.

#### Scenario: The week is over

- **WHEN** the weekly reset of the account has passed
- **THEN** the lasting limit holds again

##### Example: Used up this week only

- **GIVEN** a with a limit of 85%, and 100% for this week
- **WHEN** a is at 90% this week, and at 90% in the next week
- **THEN** a is below its limit at first, and above it then

##### Example: An extra reset

- **GIVEN** b with 100% for this week, which resets in 5 days
- **WHEN** cswap reports that b now resets in 7 days, because its quota was given back early
- **THEN** the limit for this week has ended

#### Scenario: The reset is not known

- **WHEN** cswap reports no weekly reset for the account
- **THEN** a limit for this week is refused, and a lasting one is possible

##### Example: No end of the week

- **GIVEN** b without a time for its weekly reset
- **WHEN** a limit of 100% is set for this week, and then for good
- **THEN** the first one is refused, and the second one is stored

---
### Requirement: An account can be skipped for one round

The user SHALL be able to skip an account of the queue. Until its weekly reset it SHALL NOT be offered and SHALL NOT be a reason for a question. It SHALL keep its place and its limits, and SHALL come back by itself after the reset. The account in use SHALL NOT be skipped. When the user names a skipped account for a switch, the switch SHALL be made, and its limit SHALL hold while it is in use. A limit that is set for a skipped account SHALL NOT end the skip. Removing its limit for this week SHALL end the skip.

#### Scenario: Skipped until the reset

- **WHEN** an account is skipped
- **THEN** it is passed over until its weekly reset, also when its quota expires

##### Example: Back after the reset

- **GIVEN** a, b and c, where b resets in 20 hours, and b is skipped
- **WHEN** a break comes now, and the queue looks again after the reset of b
- **THEN** nothing is asked about b and the next account is c, and then b is offered at the end of the list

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

`undo` SHALL bring back the order, the rules and the limits from before the last change that the user made to the queue or to a limit, and the state when that change was `pause`, `resume` or `stop`. It SHALL NOT switch an account, and SHALL keep what was read since then. An account whose week has reset since then SHALL stay at the end. A second `undo` SHALL bring the change back. A change that the queue made by itself is not one of these. When the account in use was not in the queue before that change, `undo` SHALL be refused. A dry run and a change that was refused SHALL leave nothing to take back.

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

---
### Requirement: More freedom needs the dialog

While a queue goes on without an answer, a new, changed or removed limit of one of its accounts, an ended skip, and an `undo` that brings back such a queue or lets it do more SHALL need the user's yes in the dialog, as other changes do. The dialog SHALL show the limits, and with one for this week also what holds after it. A yes to `undo` SHALL count only for the change that would be taken back when the dialog was shown. A skip SHALL NOT need it. While the queue waits for answers, nothing of this needs the dialog.

#### Scenario: A limit in a queue that goes on

- **WHEN** Claude changes a limit while the queue goes on without an answer
- **THEN** the user is asked in the dialog first

##### Example: Asked for a limit, not for a skip

- **GIVEN** a queue that goes on
- **WHEN** Claude sets a limit of 85% for b, and skips c
- **THEN** the dialog comes for the first with "b" and "85%", and the second is done without it

##### Example: This week and after it

- **GIVEN** a queue that goes on, and b with 100% for this week
- **WHEN** Claude sets a lasting limit of 10% for b
- **THEN** the dialog shows "100% this week, then 10%"

##### Example: A yes for another change

- **GIVEN** a queue that goes on and was stopped, and a dialog for `undo`
- **WHEN** the user takes the stop back, sets the leaving percentage to 60% and stops the queue again before the yes
- **THEN** the yes changes nothing

##### Example: Back to going on

- **GIVEN** a queue that went on until the user set it to wait
- **WHEN** Claude calls `undo`
- **THEN** the dialog comes, and before a yes nothing is stored

---
### Requirement: The limits outlive the queue

The limits SHALL be stored in `limits.json` beside `queue.json`, readable only for the user, and SHALL stay when the queue ends. A limit SHALL be possible without a queue. When the file cannot be read, nothing SHALL be switched by the queue, and `queue stop` SHALL set it aside. A queue that has a limit for one of its accounts SHALL be stored so that a version without limits does not use it.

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

#### Scenario: A version without limits

- **WHEN** one of the accounts of the queue has a limit
- **THEN** the file has a newer format

##### Example: Format 2 and back

- **GIVEN** a queue
- **WHEN** a limit is set for b and removed again
- **THEN** `queue.json` has format 2 and then format 1

---
### Requirement: What is shown names the limit

`queue show` and `cswap_queue` SHALL show for each account with a limit the step that holds now, when it rises and to what, and whether it is for this week only. A skipped account SHALL be shown with the end of the skip.

#### Scenario: A queue with limits

- **WHEN** the queue is shown
- **THEN** each account with a limit has it in its line

##### Example: Now and later

- **GIVEN** b at 40% with a limit of 85% and 95% on the last day, and c skipped
- **WHEN** the queue is shown as text and as JSON
- **THEN** the line of b has "limit 85%" and "95% from" with the time, that of c "skipped until" with the time, and the JSON has the same facts

---
### Requirement: The skill agrees on the limits with the user

No executable check: this is guidance for Claude in `SKILL.md`; the tests check only that the text is there.

When it sets up a queue, the `cswap-switch` skill SHALL tell Claude to ask how far each account may be used, unless the user has said it, and to show the limits with the order before anything is stored. Claude SHALL NOT add a limit that the user did not name; a suggestion SHALL be called one. For "not this time" or when the words leave it open, Claude SHALL use `skip`, and `remove` only when the account shall not be used any more. An account that is used up needs neither.

#### Scenario: The user says to leave an account out

- **WHEN** the user says that an account shall not be used now
- **THEN** Claude uses `skip` and says until when it holds
