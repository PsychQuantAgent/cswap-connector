## MODIFIED Requirements

### Requirement: It switches once when the account reaches the threshold

`switch-at` SHALL compare the higher of the `--from` account's 5-hour and 7-day percentages with `--at`. It SHALL NOT count per-model windows, nor a 5-hour window that resets within 1 hour or whose reset is not known. When the percentage is at or above `--at` and the `--to` account is below it, `switch-at` SHALL wait until no other process of the plugin switches, read the account list again, and decide again from that list. When the decision is the same, it SHALL run `cswap switch` for `--to`, read the account list again, and exit 0 if `--to` is active. After that it SHALL NOT switch again. It SHALL NOT switch to any other account.

#### Scenario: Threshold reached

- **WHEN** `--at` is 99, the `--from` account goes from 98 to 99, and the `--to` account is at 5
- **THEN** `cswap switch` runs once for `--to`, and `switch-at` exits 0 when `--to` is active

##### Example: From 98 to 99 percent

- **GIVEN** `--at 99`, and a at 98% at the first read and at 99% at the second
- **WHEN** `switch-at` runs
- **THEN** it switches once to b and exits 0

#### Scenario: Account without a 5-hour window

- **WHEN** the `--from` account reports only a 7-day window at 99 and a per-model window at 100
- **THEN** its usage is 99

#### Scenario: Something changes while it waits for another process

- **WHEN** another process of the plugin holds the lock, and the account in use changes meanwhile
- **THEN** `switch-at` decides from the new list

##### Example: Switched by hand meanwhile

- **GIVEN** `--at 99` and a at 99%
- **WHEN** the user switches to c while `switch-at` waits for the lock
- **THEN** it exits 4, names c, and cswap gets no `switch`

---

### Requirement: A failed switch is tried again

When the account list does not show `--to` as active after `cswap switch` ran, `switch-at` SHALL log the failure and decide again at every later read, with the same checks as before the first attempt. It SHALL NOT run `cswap switch` again before a wait has passed: 1 minute after the first failure, then 2, 5, and 10 minutes after each later one. When it is not known whether the attempt worked, 3 minutes SHALL have passed since its start too. When that read shows `--to` as active, it SHALL exit 0 without switching again. When `--until` passes after one or more failed attempts, also during a read, it SHALL exit 6.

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

---

### Requirement: It keeps a distance to the last switch

A switch of `switch-at` SHALL come 3 minutes or more after the last switch in the history of the plugin, whoever made that one. Until then `switch-at` SHALL wait and say so once, and a dry run SHALL say that it would wait. Its own switch SHALL be written to the same history: the start before `cswap switch` is called, and the time at which `--to` was seen in use after it, in the same line. When the start cannot be written, `switch-at` SHALL NOT switch, and SHALL wait and say so. A switch that has certainly failed SHALL leave no line. One of which it is not known whether it worked SHALL stay, also when `switch-at` was stopped, and SHALL count from its start. One run of `switch-at` SHALL leave one line at most. When it turns out later that the switch worked and the line cannot be completed, `switch-at` SHALL say so, and the line of the start stays. The pause after three switches in 1 hour SHALL NOT hold for it, because the user named this one switch.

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
- **THEN** the history has one line for b, with the time at which b was seen in use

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

---

### Requirement: A registration of an older version still ends

A switch or plan that an older version registered SHALL run to its end with the program of that version. `switch-at --status` and `--cancel` SHALL reach it through that program, and only if it lies in the plugin's data. Until it ended, no queue SHALL be set and no other switch SHALL be registered. The job can still be with launchd when its file is gone, because 0.7.0 removes the file first. So launchd SHALL be asked for the old label when there is no file, by `--status`, by `--cancel`, and before something is set or registered. `--cancel` SHALL end a job whose program cannot be asked, and SHALL exit 9 until launchd says that the job is not there. The file SHALL be removed only after that. When launchd does not say whether there is a job, the output SHALL say that, and SHALL NOT say that nothing is registered.

#### Scenario: Updated while a plan runs

- **WHEN** 0.7.0 registered a plan and the plugin was updated
- **THEN** the plan goes on, `--status` shows it, `--cancel` ends it, and `queue set` is refused with a line that says so

##### Example: Its own program answers

- **GIVEN** a LaunchAgent of 0.7.0 whose program is in the plugin's data
- **WHEN** `--status` and `queue set` run
- **THEN** the first prints what that program says, and the second is refused

##### Example: A program elsewhere is not run

- **GIVEN** a LaunchAgent under the old label whose program is outside the plugin's data
- **WHEN** `--status` runs
- **THEN** that program is not started, and the output says that the registration cannot be read

#### Scenario: Only launchd still has the old job

- **WHEN** the file of an old registration is gone, and its job is not
- **THEN** the job is shown, ended by `--cancel`, and nothing is set beside it

##### Example: Shown, refused and ended

- **GIVEN** an old job without its file
- **WHEN** `--status`, `queue set`, a registration and `--cancel` run
- **THEN** the first says that an older version registered a switch, the next two are refused, and the last ends the job

##### Example: The old program said to run it again

- **GIVEN** an old program that removes its file and exits 9, and a launchd that ends the job at the second try
- **WHEN** `--cancel` runs twice
- **THEN** the first exits 9, and the second ends the job

#### Scenario: launchd does not confirm

- **WHEN** the old job is still there after `--cancel`
- **THEN** the file stays, and every `--cancel` exits 9

##### Example: The file stays

- **GIVEN** an old registration whose program is gone, and a job that does not end
- **WHEN** `--cancel` runs twice
- **THEN** both exit 9, and the file is still there

#### Scenario: launchd cannot be asked

- **WHEN** there is no file, and `launchctl` fails
- **THEN** nothing claims that nothing is registered

##### Example: Not known

- **GIVEN** a `launchctl` that does not answer
- **WHEN** `--status`, `--cancel` and `queue set` run
- **THEN** none says that nothing is registered, and the last two exit 9

---

### Requirement: The end is reported at the next session start

When a registered switch, or a queue that goes round once, has ended, also with `--cancel`, it SHALL leave one report that says when and why it ended. A single switch that was made SHALL be in it with the account and the reason. When the end time passed, the report SHALL give the reason that held then, and `switch-at` in the terminal SHALL give the same: `--from` had not reached the percentage, the usage of `--to` was unknown, cswap could not be read, or the percentage was reached and the switch was not possible in time. The report SHALL start with `cswap switch report:` and not with `cswap-connector:`. A new registration SHALL keep a report that has not been shown.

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
