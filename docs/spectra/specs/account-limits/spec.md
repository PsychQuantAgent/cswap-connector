# account-limits Specification

## Purpose

How far each account may be used, how an account is left out for one round, and how the last change is taken back.

### Words used here

- **limit**: a percentage of the 7-day window of one account. It has three steps: the usual one, one for the last 24 hours before the weekly reset, and one for the last hour. 100% means that the limit of the account was really reached, as for the queue.
- **leaving percentage**: the one of the queue, `leaveAt`, for accounts without a limit of their own.
- a, b and c are accounts of a queue in this order. a is in use and has no limit, unless the example says something else.

## Requirements

### Requirement: An account can have a limit of its own

The user SHALL be able to give an account a limit from 10% to 99.9%, or 100%. Without a step for the last 24 hours, the usual one SHALL hold there; without one for the last hour, the account may be used up in it. A later step SHALL NOT be lower than an earlier one. For this account the step that holds now SHALL take the place of the leaving percentage for the 7-day window, wherever a requirement names that percentage. For the 5-hour window the leaving percentage SHALL stay, and a text SHALL NOT name one of the two for the other window. When the end of the 7-day window is not known, the usual step SHALL hold. When a change of the user makes this percentage lower for the account in use, and the queue has asked at a higher one already, it SHALL ask again. An account without a limit SHALL be treated as before.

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

##### Example: The text says which window

- **GIVEN** a queue that goes on, and a with a limit of 60%, at 20% of its week and 95% of its 5 hours
- **WHEN** a break comes, and later a is at 61% of its week and 90% of its 5 hours
- **THEN** the question names 60% of the week and 98% of the 5 hours, and the reason for the switch is "61%"

#### Scenario: A limit that is not possible

- **WHEN** a limit is below 10%, between 99.9% and 100%, above 100%, or lower in a later step
- **THEN** it is refused with one sentence, and nothing is stored

##### Example: Refused limits

- **GIVEN** a queue
- **WHEN** 9, 99.95, 101, "85 and 80 on the last day" and "85 and 80 in the last hour" are given
- **THEN** each is refused, and the queue has no limit

---
### Requirement: An account at its limit is offered again when the limit rises

An account that is not in use SHALL NOT be offered at or above its limit, or when less than 10% of its week may still be used below its limit. When the next step holds, it SHALL be offered again from its place in the list. A question about quota that expires SHALL name what may still be used, not only what is left. When a change makes an account one that is not offered while a question about it is open, the question SHALL end, and one about the account in use SHALL come again with another account, also when an older version stored the question without what it was about. The user can name such an account all the same, as one at the leaving percentage. A switch in advance (`switch-at`) SHALL keep the percentage that the user named for it, and SHALL NOT take a target that is at its own limit.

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

#### Scenario: An open question

- **WHEN** the account of an open question gets a limit that it has reached, or is skipped
- **THEN** the question ends, and the next one names another account

##### Example: Another account instead

- **GIVEN** a at 81%, and an open question that names b at 40%
- **WHEN** b gets a limit of 40%, or is skipped, and a break comes
- **THEN** the question names c

##### Example: Stored by version 0.8.0

- **GIVEN** the same, and a question that version 0.8.0 stored
- **WHEN** b is skipped, and two breaks come
- **THEN** one question comes, and it names c

---
### Requirement: A limit can hold for one week

The user SHALL be able to set a limit for this week only. It SHALL take the place of the lasting one until the weekly reset of the account, and then end by itself. An extra reset SHALL end it too. One that has ended SHALL NOT be shown, also not for an account outside the queue or after the queue has ended. When cswap does not report the time of the weekly reset, it SHALL be refused, also when the queue expects one. Removing the limit for this week SHALL bring back the lasting one.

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

##### Example: Not shown any more

- **GIVEN** a queue of a and b, and c with a limit of 60% for this week
- **WHEN** cswap reports a reset of c that is 2 days later, and the queue is shown, paused and stopped
- **THEN** no answer names the limit of c

#### Scenario: The reset is not known

- **WHEN** cswap reports no weekly reset for the account
- **THEN** a limit for this week is refused, and a lasting one is possible

##### Example: No end of the week

- **GIVEN** b without a time for its weekly reset
- **WHEN** a limit of 100% is set for this week, and then for good
- **THEN** the first one is refused, and the second one is stored

---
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
### Requirement: More freedom needs the dialog

While a queue goes on without an answer, a new, changed or removed limit of one of its accounts, an ended skip, and an `undo` that brings back such a queue or lets it do more SHALL need the user's yes in the dialog, as other changes do. The dialog SHALL show the limits, with enough of each address to tell the accounts of cswap apart, and with one for this week also what holds after it. When one limit is all that changes, it SHALL name this account, the new limit and the one before. When the limits that stay do not fit into their line, it SHALL say how many accounts have one. A yes to a limit for this week SHALL count only while the weekly reset is less than one hour from the one that was shown, and a yes to `undo` only for the change that would be taken back when the dialog was shown. A skip SHALL NOT need it. While the queue waits for answers, nothing of this needs the dialog.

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

#### Scenario: The dialog names the change

- **WHEN** two limits or two accounts look alike
- **THEN** the dialog shows the difference

##### Example: Which account and which limit

- **GIVEN** a queue that goes on with a at 85% and b, and another account of cswap with the same name at another domain
- **WHEN** Claude adds a limit of 85% for the last hour of a, or sets the other account in place of b
- **THEN** the first dialog shows 85/85/85% and before that 85%, and the second one the whole address

##### Example: A yes after the reset

- **GIVEN** a dialog for "100% this week" for b, 10 minutes before the weekly reset of b
- **WHEN** the yes comes after that reset
- **THEN** nothing is changed

##### Example: A yes, and the reset moves

- **GIVEN** a dialog for "100% this week" for b
- **WHEN** the yes comes, and cswap reports the reset of b 2 days later, or 2 seconds later over Monday 00:00 UTC
- **THEN** the first yes changes nothing, and the second one counts

##### Example: Many limits that stay

- **GIVEN** a queue that goes on with 8 accounts, and 7 of them with a limit
- **WHEN** the eighth gets one
- **THEN** the dialog has three lines of at most 110 characters, and the last one says that the limits of 7 other accounts stay

---
### Requirement: The limits outlive the queue

The limits SHALL be stored in `limits.json` beside `queue.json`, readable only for the user, and SHALL stay when the queue ends. A limit SHALL be possible without a queue. When the file cannot be read, nothing SHALL be switched by the queue or by `switch-at`, `switch-at --cancel` SHALL still work, and `queue stop` SHALL end the queue first and then set the file aside. A queue that has a limit for one of its accounts SHALL be stored so that a version without limits neither uses it nor keeps other sessions from asking. A switch in advance SHALL stay readable for such a version, so that it can cancel it, and a background job of such a version SHALL be replaced as soon as a limit counts for what it does, but never by that job itself. After a queue has ended, names, numbers and resets SHALL come from cswap and not from that queue.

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

##### Example: The job leaves itself alone

- **GIVEN** a queue that goes on with a limit for b, whose job runs an older version
- **WHEN** a look of that job switches from a to b
- **THEN** launchd gets no command, and the next session start brings the newer version

#### Scenario: cswap has lost an account

- **WHEN** the user removes the limit of an account that cswap does not list any more
- **THEN** it is removed only when it is clear which account is meant

##### Example: Two lost accounts with one address

- **GIVEN** a personal and a team account with one address, both with a limit, and both lost by cswap
- **WHEN** the limit of that address is removed, and then that of the name with the plan
- **THEN** the first is refused and gives both names, and the second removes that one

---
### Requirement: What is shown names the limit

`queue show` and `cswap_queue` SHALL show for each account with a limit the step that holds now, when it rises and to what, and whether it is for this week only. The text of an account that rests SHALL have the limit that holds when it is back instead, or the one that holds now when that time is not known. A skipped account SHALL be shown with the end of the skip. Limits of accounts that have no line of their own SHALL be named below, also when there is no queue or it has ended. For the account that a `switch-at` leaves, it SHALL say that its limit does not count. The lines of a queue that has ended SHALL name no limit, no skip and no next account.

#### Scenario: A queue with limits

- **WHEN** the queue is shown
- **THEN** each account with a limit has it beside or below its bar

##### Example: Now and later

- **GIVEN** b at 40% with a limit of 85% and 95% on the last day, and c skipped
- **WHEN** the queue is shown as text and as JSON
- **THEN** the line of b has "until 85%", the text below it "95% from" with the time, that of c "skipped" and "back" with the time, and the JSON has the same facts

##### Example: Only this week, then another one

- **GIVEN** b with a limit of 100% for this week and a lasting one of 85%
- **WHEN** the queue is shown, and again after b was skipped
- **THEN** the text below b says that the limit is only for this week and that 85% comes then, and while b rests its line has "until 85%"

##### Example: Without a time

- **GIVEN** b with a limit of 85%, which cswap does not list any more
- **WHEN** the queue is shown
- **THEN** the line of b has "not in cswap any more" and "until 85%"

#### Scenario: An ended queue is shown

- **WHEN** a queue that goes round once has ended with more than one account left
- **THEN** its lines say nothing about limits

##### Example: After a switch by hand

- **GIVEN** a, b and c, a limit of 60% for a for this week, b skipped, and an end by a switch by hand to c
- **WHEN** the resets of a and b move by 2 days, and the queue is shown as text and as JSON
- **THEN** neither has a limit, a skip or a next account

---
### Requirement: The skill agrees on the limits with the user

No executable check: this is guidance for Claude in `SKILL.md`; the tests check only that the text is there.

When it sets up a queue, the `cswap-switch` skill SHALL tell Claude to ask how far each account may be used, unless the user has said it, and to show the limits with the order before anything is stored. Claude SHALL NOT add a limit that the user did not name; a suggestion SHALL be called one. For "not this time" or when the words leave it open, Claude SHALL use `skip`, and `remove` only when the account shall not be used any more. An account that is used up needs neither.

#### Scenario: The user says to leave an account out

- **WHEN** the user says that an account shall not be used now
- **THEN** Claude uses `skip` and says until when it holds

---
### Requirement: The user hears when no other account is offered

When the account in use has reached a limit of its own below 100% and no other account is offered, the user SHALL be told once for this limit: what was used, and why each of the others is not offered. It is no question, and the question SHALL still come when an account is offered again. After a change that moves this limit, the user SHALL be told again. The text SHALL name the accounts that `queue switch` takes all the same, or none. After a rate limit, cswap's own choice SHALL NOT be proposed when an account of the running queue is not offered because of a skip or a limit of its own, and in every other state, also without a queue, when that choice is such an account, or when this cannot be known: `limits.json` cannot be read, or the user has a limit below 100% or a skip for that address and the accounts cannot be read. Claude SHALL be told the limit or the skip as the reason, and not another obstacle of the account. Claude SHALL be told that instead, without a notification. This does not keep an account with a larger plan from being proposed in place of one with a small plan (capability `switch-proposal`).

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

---
### Requirement: A limit without an organization counts for each account with its address

An older cswap does not report the organization of an account. A limit or a skip that was set then has only the email address. When cswap reports two accounts with this address later, it SHALL hold for both of them until it is set again for one of them by its number, because it is not known which one was meant and keeping one back too much does less harm.

No executable check: the matching of accounts without an organization is tested in `account-identity`.

#### Scenario: Two accounts later

- **WHEN** cswap reports two accounts with the address of a limit that has no organization
- **THEN** the limit holds for both
