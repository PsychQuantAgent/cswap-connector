## MODIFIED Requirements

### Requirement: It keeps a distance to the last switch

A switch of `switch-at` SHALL come 3 minutes or more after the last switch in the history of the plugin, whoever made that one. Until then `switch-at` SHALL wait and say so once, and a dry run SHALL say that it would wait. Its own switch SHALL be written to the same history: the start before `cswap switch` is called, and the time at which cswap reported success, or at which `--to` was seen in use, in the same line. When the start cannot be written, `switch-at` SHALL NOT switch, and SHALL wait and say so. A switch that has certainly failed SHALL leave no line. One of which it is not known whether it worked SHALL stay, also when `switch-at` was stopped, and SHALL count from its start. Each attempt SHALL have a line of its own, because one with an unknown result can have worked and counts. When `--to` turns out to be in use later, `switch-at` SHALL complete the line. There are only two cases in which it does not: the line cannot be written, or nobody knew the result for more than 10 minutes, so that the change can also be one by hand. In both it SHALL exit 0 and say so, and the line of the start stays. The pause after three switches in 1 hour SHALL NOT hold for it, because the user named this one switch.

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

---
### Requirement: A failed switch is tried again

When the account list does not show `--to` as active after `cswap switch` ran, `switch-at` SHALL log the failure and decide again at every later read, with the same checks as before the first attempt. It SHALL NOT run `cswap switch` again before a wait has passed: 1 minute after the first failure, then 2, 5, and 10 minutes after each later one. When it is not known whether the attempt worked, 3 minutes SHALL have passed since its start too. When that read shows `--to` as active, it SHALL exit 0 without switching again. When it is known that the switch worked, and a later read shows another account as active, someone has switched by hand after it: `switch-at` SHALL exit 4 without switching again, and SHALL name the account that was left. When `--until` passes after one or more failed attempts, also during a read, it SHALL exit 6. But when cswap has reported the last switch as done and the accounts could not be read after it, `switch-at` SHALL exit 0, SHALL say just that, and SHALL tell the running sessions.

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
### Requirement: The end is reported at the next session start

When a registered switch, or a queue that goes round once, has ended, also with `--cancel`, it SHALL leave one report that says when and why it ended. A single switch that was made SHALL be in it with the account and the reason. When cswap has reported the switch as done and the accounts could not be read after it until the end time, the report SHALL say that, and the running sessions SHALL be told. When a switch was tried and its result is not known when the end time passes, the report SHALL say that, and SHALL NOT say that nothing was switched. Otherwise, when the end time passed, the report SHALL give the reason that held then, and `switch-at` in the terminal SHALL give the same: `--from` had not reached the percentage, the usage of `--to` was unknown, cswap could not be read, or the percentage was reached and the switch was not possible in time. The report SHALL start with `cswap switch report:` and not with `cswap-connector:`. A new registration SHALL keep a report that has not been shown.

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

- **GIVEN** a registered switch, a `cswap switch b` that worked but did not end in time, and a cswap that could not be read after it
- **WHEN** the end time passes while cswap still cannot be read
- **THEN** the report says when the switch to b was tried and that it is not known whether it worked

##### Example: Reported by cswap and not seen

- **GIVEN** a registered switch and one in the terminal, a `cswap switch b` that cswap reports as done, and a cswap that cannot be read after it
- **WHEN** the end time passes
- **THEN** both say that cswap reported the switch to b and when, the sessions are told once, and the one in the terminal exits 0

---
### Requirement: At 100 the limit itself is the threshold

For a single switch, `--at` SHALL accept a percentage from 40 to 99.9, or 100, and nothing else. With `--at 100`, `--from` SHALL count as having reached the threshold only when it shows at least 99% and Claude Code logged the error of a request that this limit stopped. Errors SHALL count from the registration on, also after a restart, or without `--background` from the start of the command, before its first read. An error of the 5-hour limit SHALL count only when the 5-hour window is a reason, and one of the weekly limit only for the 7-day window. The logs do not say which account an error belongs to. So an error of another account, from a session of `cswap run`, SHALL count when it names the same window and the same reset as that of `--from`, which then shows at least 99% itself: the switch comes a little early, and nothing better is known. While only the error is missing, a run in a terminal SHALL say what `--from` shows and that no request stopped by its limit was found. The dry run SHALL NOT read the logs. The end time, the retries, the single success and the end after a manual switch SHALL be as for every other `--at`.

#### Scenario: Shown but not reached

- **WHEN** `--at` is 100, `--from` shows 100, and no request was stopped by its limit before `--until`
- **THEN** `switch-at` never runs `cswap switch` and exits 5

#### Scenario: Reached

- **WHEN** `--at` is 100, `--from` shows 99 or 100, and its limit stops a request
- **THEN** `cswap switch` runs once for `--to` at the next reading

##### Example: The error, not the percentage

- **GIVEN** `--at 100`, and a at 100% for several reads
- **WHEN** Claude Code logs that the limit of a stopped a request
- **THEN** the next read switches once to b, and none before it did

##### Example: A request that fails during the first read

- **GIVEN** `--at 100`, and a at 100%
- **WHEN** the limit of a stops a request while the first read is running
- **THEN** the next read switches to b

#### Scenario: Between 99.9 and 100

- **WHEN** `--at` is 99.95
- **THEN** `switch-at` exits 2

#### Scenario: The error of another window

- **WHEN** the 5-hour limit stopped a request, and that window resets within 1 hour
- **THEN** the 7-day window does not count as used up

##### Example: The 5-hour limit

- **GIVEN** a at 100% of its 5 hours, which reset in 30 minutes, and at 99% of its week
- **WHEN** the logs have an error of the 5-hour limit, and in another case one of the weekly limit
- **THEN** only in the second case the limit was reached

---
### Requirement: The wrapper reports failures for switch-at

When the wrapper script cannot run the binary, it SHALL print one line to stderr and exit 7 for `queue`, `switch-at` and `plan-rules`, and SHALL still exit 0 for every other subcommand. This SHALL also hold for a program named by `CSWAP_CONNECTOR_BIN` that cannot be started. When the binary is missing, these three SHALL start or join the background install and wait for it.

#### Scenario: Binary cannot be installed

- **WHEN** the wrapper runs `queue` or `switch-at` and the binary is missing and cannot be downloaded
- **THEN** it exits 7 with one line on stderr

##### Example: No download

- **GIVEN** no binary, and a release that cannot be downloaded
- **WHEN** the wrapper runs `queue --status`, `switch-at --status` and `plan-rules --status`
- **THEN** each exits 7 with one line on stderr

##### Example: An override that cannot be started

- **GIVEN** `CSWAP_CONNECTOR_BIN` names a file that is marked as a program and that this Mac cannot run
- **WHEN** the wrapper runs `switch-at`, `queue` and `plan-rules`, and then hooks
- **THEN** the first three exit 7 with a line on stderr, and the hooks exit 0
