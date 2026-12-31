## MODIFIED Requirements

### Requirement: A failed switch is tried again

When the account list does not show `--to` as active after `cswap switch` ran, `switch-at` SHALL log the failure and decide again at every later read, with the same checks as before the first attempt. It SHALL NOT run `cswap switch` again before a wait has passed: 1 minute after the first failure, then 2, 5, and 10 minutes after each later one. When it is not known whether the attempt worked, 3 minutes SHALL have passed since its start too. When that read shows `--to` as active, it SHALL exit 0 without switching again. When it is known that the switch worked, and a later read shows another account as active, someone has switched by hand after it: `switch-at` SHALL exit 4 without switching again, and SHALL name the account that was left. When `--until` passes after one or more failed attempts, also during a read, it SHALL exit 6.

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

---

### Requirement: It keeps a distance to the last switch

A switch of `switch-at` SHALL come 3 minutes or more after the last switch in the history of the plugin, whoever made that one. Until then `switch-at` SHALL wait and say so once, and a dry run SHALL say that it would wait. Its own switch SHALL be written to the same history: the start before `cswap switch` is called, and the time at which cswap reported success, or at which `--to` was seen in use, in the same line. When the start cannot be written, `switch-at` SHALL NOT switch, and SHALL wait and say so. A switch that has certainly failed SHALL leave no line. One of which it is not known whether it worked SHALL stay, also when `switch-at` was stopped, and SHALL count from its start. One run of `switch-at` SHALL leave one line at most. When `--to` turns out to be in use later, `switch-at` SHALL complete the line. There are only two cases in which it does not: the line cannot be written, or nobody knew the result for more than 10 minutes, so that the change can also be one by hand. In both it SHALL exit 0 and say so, and the line of the start stays. The pause after three switches in 1 hour SHALL NOT hold for it, because the user named this one switch.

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
- **THEN** the history has one line for b, with the time at which cswap reported it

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

---

### Requirement: It can outlive the terminal and the session

With `--background`, `switch-at` SHALL check the arguments against the account list, read the list again with the lock, and store the switch as a queue of these two accounts that goes round once, goes on without an answer and asks nothing. It SHALL exit 0 with a line that starts with `registered:`, or with `ended at once:` when the switch was due already. launchd SHALL start one look every `--interval` seconds, 10 seconds at least. When the switch was made, or can no longer be made, nothing SHALL be left with launchd. The line SHALL start with `registered:` only when this switch is stored. When it cannot be stored, or launchd refuses it, `switch-at` SHALL exit 9 and nothing SHALL be registered. A `cswap switch` that was tried before that SHALL be named in the output, and SHALL stay in the history and count for 3 minutes when it is not known whether it worked.

#### Scenario: Registered in the background

- **WHEN** `switch-at --from a@example.com --to b@example.com --at 95 --background` is run and a@example.com reaches 95% later
- **THEN** b@example.com is in use, the LaunchAgent is gone, and the next session start reports it

##### Example: It ends with its switch

- **GIVEN** the switch from a to b at 95% is registered
- **WHEN** a background look sees a at 95%
- **THEN** cswap switched once to b, the LaunchAgent is gone, and one report waits

#### Scenario: Changed between the check and the registration

- **WHEN** another account is in use when the list is read again
- **THEN** nothing is switched, and the output says why

##### Example: Switched by hand

- **GIVEN** a at 96% was active when the arguments were checked, and c is active now
- **WHEN** the switch from a to b at 95% is registered
- **THEN** it ends at once, cswap gets no `switch`, and the output names c

#### Scenario: It cannot be stored

- **WHEN** the folder of the queue cannot be written, and the file of an ended queue is in it
- **THEN** nothing is registered, and the output says so

##### Example: The file of an ended one

- **GIVEN** a switch that was registered and cancelled, and a folder `.cswap` that cannot be written since
- **WHEN** another one is registered
- **THEN** it exits 9, and there is no LaunchAgent

#### Scenario: launchd refuses it

- **WHEN** the switch was due and tried at once, and launchd does not accept the LaunchAgent
- **THEN** the switch is not forgotten

##### Example: Tried and then refused

- **GIVEN** a at 97%, a `cswap switch b` that does not end in time, and a launchd that refuses
- **WHEN** the switch from a to b at 95% is registered
- **THEN** it exits 9 and names the switch to b, the history has it, and `queue switch` is refused for 3 minutes

#### Scenario: The Mac sleeps while it switches

- **WHEN** the Mac sleeps during `cswap switch`, which then works
- **THEN** the switch counts as made

##### Example: Twenty minutes

- **GIVEN** the switch from a to b at 95% is registered, and a Mac that sleeps for 20 minutes during `cswap switch b`
- **WHEN** the background look sees b in use
- **THEN** the report says that it switched to b

---

### Requirement: The end is reported at the next session start

When a registered switch, or a queue that goes round once, has ended, also with `--cancel`, it SHALL leave one report that says when and why it ended. A single switch that was made SHALL be in it with the account and the reason. When a switch was tried and its result is not known when the end time passes, the report SHALL say that, and SHALL NOT say that nothing was switched. Otherwise, when the end time passed, the report SHALL give the reason that held then, and `switch-at` in the terminal SHALL give the same: `--from` had not reached the percentage, the usage of `--to` was unknown, cswap could not be read, or the percentage was reached and the switch was not possible in time. The report SHALL start with `cswap switch report:` and not with `cswap-connector:`. A new registration SHALL keep a report that has not been shown.

#### Scenario: Cancelled after it ended by itself

- **WHEN** a run has ended by itself and `--cancel` runs before its LaunchAgent is gone
- **THEN** the report of the run is kept and no second one is written

##### Example: One report for one run

- **GIVEN** a report of a run
- **WHEN** the same run writes a second one, and a new run is registered and ends
- **THEN** the next session start has the first report of each run

#### Scenario: The end time passes

- **WHEN** the end time passes without a switch
- **THEN** the report and the last line name what stood in the way at the end

##### Example: In the background

- **GIVEN** a switch from a to b at 95%
- **WHEN** the end time passes with a at 97% and the usage of b unknown, with a at 97% and a switch by the queue a minute ago, with a at 50%, or while cswap cannot be read
- **THEN** each report gives its own reason, and only the third says that a did not reach 95%

##### Example: In the terminal

- **GIVEN** `switch-at --at 99`
- **WHEN** `--until` passes in the same four situations
- **THEN** the last line gives the same reasons

##### Example: Tried without a known result

- **GIVEN** a registered switch, a `cswap switch b` that worked, and a cswap that could not be read after it
- **WHEN** the end time passes while cswap still cannot be read
- **THEN** the report says when the switch to b was tried and that it is not known whether it worked
