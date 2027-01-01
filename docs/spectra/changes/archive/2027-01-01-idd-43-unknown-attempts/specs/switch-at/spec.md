## MODIFIED Requirements

### Requirement: A failed switch is tried again

When the account list does not show `--to` as active after `cswap switch` ran, `switch-at` SHALL log the failure and decide again at every later read, with the same checks as before the first attempt. It SHALL NOT run `cswap switch` again before a wait has passed: 1 minute after the first failure, then 2, 5, and 10 minutes after each later one. When it is not known whether the attempt worked, 3 minutes SHALL have passed since its start too. When that read shows `--to` as active, it SHALL exit 0 without switching again. When it is known that the switch worked, and a later read shows another account as active, someone has switched by hand after it: `switch-at` SHALL exit 4 without switching again, and SHALL name the account that was left. When it has run `cswap switch` three times within an hour and nobody knows the result of any of these, it SHALL NOT run it again: each of them can have worked, and frequent switching can get accounts flagged. It SHALL then end with exit 6 and say why, but only when the next attempt would be due, so that a late success is still seen. With `--background` the same SHALL hold, and the report SHALL say it. An attempt that has certainly failed SHALL NOT count, and neither SHALL one of an earlier `switch-at`. Every other attempt of the plugin from the same account to the same one since its start SHALL count too, such as those of another `switch-at` in the background, because it is the same switch. A clock that is set back SHALL NOT take the limit away. When `--until` passes after one or more failed attempts, also during a read, it SHALL exit 6. But when cswap has reported the last switch as done and the accounts could not be read after it, `switch-at` SHALL exit 0, SHALL say just that, and SHALL tell the running sessions.

#### Scenario: Failure followed by a success

- **WHEN** the first `cswap switch` fails and `--from` is still active and above the threshold at the first read after the wait
- **THEN** `cswap switch` runs a second time, and `switch-at` exits 0 when `--to` is active

#### Scenario: Attempt that worked after all

- **WHEN** `cswap switch` timed out and the next read shows `--to` as active
- **THEN** `switch-at` exits 0 and does not run `cswap switch` again

#### Scenario: Switch that keeps failing

- **WHEN** every attempt fails and `--interval` is 60 seconds
- **THEN** the waits before the next attempts are 1, 2, 5, 10 and 10 minutes

#### Scenario: The result is unknown

- **WHEN** `cswap switch` was stopped at its time limit, or the list cannot be read after it
- **THEN** the next attempt comes 3 minutes after the start of this one at the earliest

##### Example: Three minutes, not one

- **GIVEN** `cswap switch b` does not end in time, and a stays in use
- **WHEN** `switch-at` goes on
- **THEN** `cswap switch` runs a second time 3 minutes after the first

#### Scenario: Someone goes back by hand after the switch

- **WHEN** cswap reported that it switched, the list could not be read after it, and the next read shows `--from` as active
- **THEN** `switch-at` does not switch a second time

##### Example: Back to the first account

- **GIVEN** `cswap switch b` that worked, a list that could not be read after it, and a user who then switches back to a
- **WHEN** `switch-at` reads again
- **THEN** it exits 4, says that the account was changed by hand from b to a, and cswap got one `switch`

#### Scenario: Nobody knows whether it worked, three times

- **WHEN** `cswap switch` ran three times within an hour, and the result of none is known
- **THEN** `switch-at` ends instead of running it a fourth time

##### Example: In a terminal

- **GIVEN** a at 99%, and a `cswap switch b` that never ends in time
- **WHEN** `switch-at --at 99` runs
- **THEN** cswap gets a `switch` after 0, 3 and 6 minutes, and after 11 minutes `switch-at` exits 6 and says that it was started 3 times and that the result is not known

##### Example: The third one worked after all

- **GIVEN** the same
- **WHEN** b is in use at a read before the fourth attempt would be due
- **THEN** it exits 0

##### Example: Certain failures do not count

- **GIVEN** a `cswap switch b` that always fails for certain, and in another case one that does so between attempts that do not end in time
- **WHEN** `switch-at` runs
- **THEN** the first goes on until `--until`, and the second ends after three attempts with an unknown result

##### Example: An hour later

- **GIVEN** two attempts with an unknown result, and a Mac that then sleeps for two hours
- **WHEN** `switch-at` goes on
- **THEN** it tries again, and ends when b is in use

##### Example: Two at the same time

- **GIVEN** a registered switch from a to b and one in a terminal, and a `cswap switch b` that never ends in time
- **WHEN** both run
- **THEN** there are three attempts together, and both end

##### Example: The clock goes back

- **GIVEN** a `cswap switch b` that never ends in time
- **WHEN** the clock goes back by 5 or 30 minutes after `switch-at` has begun, in a terminal and in the background
- **THEN** it ends after three attempts all the same

##### Example: In the background

- **GIVEN** a registered switch, and a `cswap switch b` that never ends in time
- **WHEN** launchd starts looks until it has ended, and the user registers the same switch again 5 minutes later
- **THEN** each of the two ends after three attempts, leaves nothing with launchd, and the report says why

---
### Requirement: It keeps a distance to the last switch

A switch of `switch-at` SHALL come 3 minutes or more after the last switch in the history of the plugin, whoever made that one. Until then `switch-at` SHALL wait and say so once, and a dry run SHALL say that it would wait. Its own switch SHALL be written to the same history: the start before `cswap switch` is called, and the time at which cswap reported success, or at which `--to` was seen in use, in the same line. When the start cannot be written, `switch-at` SHALL NOT switch, and SHALL wait and say so. A switch that has certainly failed SHALL leave no line. One of which it is not known whether it worked SHALL stay, also when `switch-at` was stopped, and SHALL count from its start. Each attempt SHALL have a line of its own, because one with an unknown result can have worked and counts. When `--to` turns out to be in use later, `switch-at` SHALL complete the line. There are only two cases in which it does not: the line cannot be written, or nobody knew the result for more than 10 minutes, so that the change can also be one by hand. In both it SHALL exit 0 and say so, and the line of the start stays. The pause after three switches in 1 hour SHALL NOT hold for it, because the user named this one switch; its own attempts with an unknown result have a limit ("A failed switch is tried again").

#### Scenario: Shortly after another switch

- **WHEN** the threshold is reached less than 3 minutes after the last switch
- **THEN** `switch-at` waits until the 3 minutes have passed

##### Example: One minute later

- **GIVEN** a switch of the queue one minute ago, and a at 99%
- **WHEN** `switch-at --at 99` runs with an interval of 60 seconds
- **THEN** it says once that it waits, switches 2 minutes later, and the history has both switches

##### Example: A dry run

- **GIVEN** a switch of the queue one minute ago, and in another case four minutes ago
- **WHEN** `switch-at --dry-run` runs
- **THEN** it exits 8 in the first case and 0 in the second

#### Scenario: Its result is unknown

- **WHEN** `switch-at` ends or is stopped before it is known whether its switch worked
- **THEN** the switch counts for 3 minutes from its start, for the queue and for `switch-at`

##### Example: Ended at its end time

- **GIVEN** `cswap switch b` did not end in time, and `--until` passed then
- **WHEN** `queue switch c` runs 130 seconds and 3 minutes after the start
- **THEN** the first is refused, the second is made, and the history has one line for the switch to b

##### Example: Stopped with Ctrl-C

- **GIVEN** `switch-at` was stopped while `cswap switch b` ran
- **WHEN** the history is read
- **THEN** it has the switch to b, and says that it is not known whether it worked

#### Scenario: The history

- **WHEN** `cswap switch` was called
- **THEN** the history has what is known about it

##### Example: One line for one switch

- **GIVEN** `cswap switch b` did not end in time, and in another case it failed for certain; the next attempt works
- **WHEN** `switch-at` ends
- **THEN** the history has one line for b with the time at which cswap reported it, and in the first case a line of the first attempt with an unknown result before it

##### Example: Seen while another process has the lock

- **GIVEN** a switch to b that did not end in time and has worked
- **WHEN** `switch-at` sees b in use while another process holds the lock
- **THEN** it exits 0, says that the history could not be completed, and the line of the start is there

##### Example: No history, no switch

- **GIVEN** a history that cannot be written
- **WHEN** a reaches the threshold
- **THEN** cswap gets no `switch`, and `switch-at` says why it waits

##### Example: Failed for certain

- **GIVEN** `cswap switch b` failed, and a is still in use
- **WHEN** `--until` passes
- **THEN** the history has no line, and `switch-at` exits 6

##### Example: Seen after an hour

- **GIVEN** `cswap switch b` that worked, a list that could not be read after it, and a Mac that then sleeps for an hour
- **WHEN** `switch-at` reads again
- **THEN** it exits 0, and the history says that the switch worked

##### Example: Nobody knew the result

- **GIVEN** the same, but `cswap switch b` did not end in time
- **WHEN** `switch-at` reads again after an hour
- **THEN** it exits 0, says that the history keeps the switch as one of unknown result, and the line stays
