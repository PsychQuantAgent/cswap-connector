# switch-at Specification

## Purpose

`switch-at` carries out one account switch that the user agreed to in advance: when the named active account reaches a named usage, it switches to one named account and ends. It can run in a terminal, or outside any session, with short looks that launchd starts.

## Requirements

### Requirement: Arguments are checked before watching starts

`switch-at` SHALL require `--from`, `--to` and `--at`, and SHALL accept `--until`, `--interval`, and one of `--dry-run` and `--background`. It SHALL print one line to stderr and exit 2, without switching, when an argument is missing, unknown, repeated or invalid. `--at` SHALL be from 40 to 99.9, or 100 for the limit itself. `--interval` SHALL be from 1 to 3600 seconds; without it, "The time between two reads" holds. `--until` SHALL be an ISO 8601 time with an offset, in the future; it defaults to the 7-day reset time of the `--from` account read at the start.

#### Scenario: Invalid arguments

- **WHEN** `switch-at` starts with one of the arguments below
- **THEN** it exits 2 with one line that names the problem, and never runs `cswap switch`

##### Example: rejected arguments

| Argument | Reason |
| --- | --- |
| `--to` equal to `--from` | same account |
| `--to nobody@example.com` | not in `cswap list` |
| `--at 39` or `--at 99.95` | neither from 40 to 99.9 nor 100 |
| `--until 2026-12-28T14:00:00` | no offset |
| `--until` one hour ago | in the past |

##### Example: An option given twice

- **GIVEN** valid arguments and `--dry-run --dry-run`
- **WHEN** `switch-at` starts
- **THEN** it exits 2 and says that `--dry-run` is given twice

---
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


<!-- @trace
source: idd-43-unknown-attempts
updated: 2027-01-01
code:
  - Sources/CswapCore/SwitchAtUsage.swift
  - Sources/CswapCore/QueueStore.swift
  - Tests/CswapCoreTests/SwitchResultTests.swift
  - Sources/CswapCore/QueueLook.swift
  - Sources/CswapCore/QueueText.swift
  - Sources/CswapCore/QueueSwitch.swift
  - Tests/CswapCoreTests/SwitchAtStartTests.swift
  - Sources/CswapCore/SwitchAt.swift
  - Tests/CswapCoreTests/SwitchAtQueueTests.swift
-->

---
### Requirement: It stops without switching when the agreement no longer fits

`switch-at` SHALL exit without switching when `--until` has passed (exit 5), when another account than `--from` is active (exit 4), or when `--from` has reached `--at` and the `--to` account is at or above `--at` or no longer in the list (exit 3).

#### Scenario: Someone switched by hand

- **WHEN** the active account is neither `--from` nor unknown
- **THEN** `switch-at` exits 4, even when `--from` is above the threshold

#### Scenario: Target is full

- **WHEN** `--from` reaches 99 and `--to` is at 100
- **THEN** `switch-at` exits 3

#### Scenario: Time is up

- **WHEN** `--until` passes before the threshold is reached
- **THEN** `switch-at` exits 5

---
### Requirement: An unknown target is waited for

When `--from` has reached `--at` and the usage of `--to` is unknown or outdated, `switch-at` SHALL log once that it is waiting, and why when the target needs a login (capability `account-login`), and SHALL keep polling. With `--background`, each look SHALL use the same rule. It SHALL NOT switch until the usage of `--to` is known and below `--at`.

#### Scenario: Target becomes readable

- **WHEN** `--from` is at 99, the usage of `--to` is unknown in two polls, and the third shows it at 5
- **THEN** `switch-at` logs the wait once and switches on the third poll

##### Example: In the background too

- **GIVEN** a at 96%, and b with a 5-hour window whose reset has passed
- **WHEN** `switch-at --from a --to b --at 95 --background` runs, and cswap reports b as it is now 2 minutes later
- **THEN** nothing is switched at first, and the next look switches to b

---
### Requirement: Failed and stale readings never cause a switch

`switch-at` SHALL keep polling when a read fails, when no account is active, when the `--from` account's `usageStatus` is not `ok`, or when a counted window's reset time has passed. It SHALL ignore `lastGoodUsage` when it compares usage. When the first read fails, it SHALL try 3 times in total and then exit 7; a dry run tries once.

#### Scenario: Stale reading above the threshold

- **WHEN** `usageStatus` is `unavailable` and `lastGoodUsage` shows 100
- **THEN** `switch-at` keeps polling and does not switch

#### Scenario: Reads fail for a while

- **WHEN** two polls fail and the third shows `--from` at 99
- **THEN** `switch-at` switches on the third poll

---
### Requirement: Progress and outcome are printed as they happen

`switch-at` SHALL print a line when it starts, a line each time the usage or the read status changes, and a last line that states the outcome. Each line SHALL be written immediately, without buffering.

#### Scenario: Unchanged usage

- **WHEN** three polls in a row return the same percentages
- **THEN** one usage line is printed

---
### Requirement: Dry run reports one decision

With `--dry-run`, `switch-at` SHALL read the list once, print what it would do now, and exit without running `cswap switch`. It SHALL exit 0 when it would switch, 8 when it would keep waiting, and otherwise with the code of the matching outcome.

#### Scenario: Dry run at the threshold

- **WHEN** `--from` is at 99, `--to` is at 5 and `--dry-run` is given
- **THEN** the last line starts with `would switch:` and `cswap switch` is not run

#### Scenario: Dry run without an answer

- **WHEN** `--dry-run` is given and cswap does not answer
- **THEN** `switch-at` exits 7 and does not try again

##### Example: One read

- **GIVEN** a cswap that does not answer in time
- **WHEN** `switch-at --dry-run` runs
- **THEN** cswap is read once, and the exit code is 7

---
### Requirement: It can outlive the terminal and the session

With `--background`, `switch-at` SHALL check the arguments against the account list, read the list again with the lock, and store the switch as a queue of these two accounts that goes round once. It SHALL exit 0 with a line that starts with `registered:`, or with `ended at once:` when the switch was due already. launchd SHALL start one look every `--interval` seconds, 10 seconds at least, or every minute without it. When the switch was made, or can no longer be made, nothing SHALL be left with launchd, also when one of the accounts has a limit of its own. The line SHALL start with `registered:` only when this switch is stored. When it cannot be stored, or launchd refuses it, `switch-at` SHALL exit 9 and nothing SHALL be registered. A `cswap switch` that was tried before that SHALL be named in the output, and SHALL stay in the history and count for 3 minutes when it is not known whether it worked.

#### Scenario: Registered in the background

- **WHEN** `switch-at --from a@example.com --to b@example.com --at 95 --background` is run and a@example.com reaches 95% later
- **THEN** b@example.com is in use, the LaunchAgent is gone, and the next session start reports it

##### Example: It ends with its switch

- **GIVEN** the switch from a to b at 95% is registered
- **WHEN** a background look sees a at 95%
- **THEN** cswap switched once to b, the LaunchAgent is gone, and one report waits

##### Example: Due at once, with a limit

- **GIVEN** b with a limit of 90%, and a at 96%
- **WHEN** the switch from a to b at 95% is registered
- **THEN** it ends at once with b in use, and there is no LaunchAgent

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
### Requirement: Only one can be registered

`--background` SHALL exit 9 with one line that shows what is there when a queue, or a switch or plan of an older version, has not ended. It SHALL say so before it reads cswap. It SHALL replace one that has ended.

#### Scenario: Second registration

- **WHEN** one is registered and `--background` runs again
- **THEN** it exits 9, and the existing one keeps running unchanged

##### Example: A queue is there already

- **GIVEN** a queue of a and b
- **WHEN** `switch-at --background` runs
- **THEN** it exits 9, names the queue, and the queue is unchanged

##### Example: Said before anything about the usage

- **GIVEN** a registered switch from a to b, and b that is in use now
- **WHEN** `switch-at --from a --to b --at 99 --background` runs
- **THEN** it exits 9 and names the registered switch, and cswap is not called

---
### Requirement: A registered switch can be inspected and cancelled

`switch-at --status` SHALL print whether one is registered, its accounts, threshold and end time. When none is registered, it SHALL print how the last one ended, if there was one. `switch-at --cancel` SHALL remove the registered one, but not a queue that `queue set` made. It SHALL ask launchd also when no file is there, and SHALL leave a job that belongs to another Claude config folder. It SHALL exit 9 when launchd does not confirm that the job is gone.

#### Scenario: Cancel

- **WHEN** one is registered and `--cancel` runs
- **THEN** its LaunchAgent is gone, and `--status` prints that nothing is registered

##### Example: Cancelled and gone

- **GIVEN** the switch from a to b is registered
- **WHEN** `--cancel` and then `--status` run
- **THEN** the first prints `cancelled:`, the second `nothing is registered`

##### Example: Only launchd still has it

- **GIVEN** a registered switch whose LaunchAgent file and `queue.json` were deleted
- **WHEN** `--cancel` runs
- **THEN** the job is gone from launchd

---
### Requirement: Only the user's request starts it

No hook and no MCP tool SHALL start `switch-at` or run `cswap switch`. The `cswap-switch` skill SHALL tell Claude to run `switch-at` only when the user, in the conversation, names the target account and the threshold, and SHALL state that a preview, a note or a high percentage is never a reason to run it. The skill SHALL use `--background` and tell the user how to see its status and cancel it.

#### Scenario: Hooks and MCP tools never switch

- **WHEN** the hook declarations, the hook code and the MCP server are searched
- **THEN** none of them mentions `switch-at` as a command to run or uses `AccountSwitcher`

##### Example: Only two files may switch

- **GIVEN** the sources of the program
- **WHEN** they are searched for the component that switches
- **THEN** only the files for `switch-at` and for the switch of a queue use it

---
### Requirement: The wrapper reports failures for switch-at

When the wrapper script cannot run the binary, it SHALL print one line to stderr and exit 7 for `queue`, `switch-at` and `plan-rules`, and SHALL still exit 0 for every other subcommand. This SHALL also hold for a program named by `CSWAP_CONNECTOR_BIN` that cannot be started, with the shell that macOS has as `/bin/sh` unless someone has changed it. When the binary is missing, these three SHALL start or join the background install and wait for it.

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
### Requirement: The status shows the estimate

While a switch is registered, `--status` SHALL show the estimate for the account that it leaves, from the recorded percentages, when that account is the one in use and there is an estimate. It SHALL NOT call cswap for it.

#### Scenario: Nothing is registered

- **WHEN** `--status` runs and nothing is registered
- **THEN** no estimate is shown

##### Example: Not asked for

- **GIVEN** nothing is registered
- **WHEN** `--status` runs
- **THEN** the estimate is not worked out

##### Example: Shown below the switch

- **GIVEN** a registered switch from a to b, and an estimate for a
- **WHEN** `--status` runs
- **THEN** the last line is the estimate, and cswap is not read

#### Scenario: Another account is in use

- **WHEN** the last recorded percentages are those of another account
- **THEN** no estimate is shown

##### Example: Its estimate is left out

- **GIVEN** percentages of a that were recorded last
- **WHEN** the estimate for a and the one for b are asked for
- **THEN** there is a line for a and none for b

---
### Requirement: At 100 the limit itself is the threshold

For a single switch, `--at` SHALL accept a percentage from 40 to 99.9, or 100, and nothing else. With `--at 100`, `--from` SHALL count as having reached the threshold only when it shows at least 99% and Claude Code logged the error of a request that this limit stopped. Errors SHALL count from the registration on, also after a restart, or without `--background` from the start of the command, before its first read. When a look finds that the clock of the Mac was set back, an error that is logged after that SHALL count as well. When the clock went back by less than the time since the look before, no look can find that, and an error can be missed. Errors from up to 10 minutes before the look that notices it, and those of a clock that was ahead, can count too, also ones of the account before; they still have to name the reset of the window in use. An error of the 5-hour limit SHALL count only when the 5-hour window is a reason, and one of the weekly limit only for the 7-day window. The logs do not say which account an error belongs to. So an error of another account, from a session of `cswap run`, SHALL count when it names the same window and the same reset as that of `--from`, which then shows at least 99% itself: the switch comes a little early, and nothing better is known. While only the error is missing, a run in a terminal SHALL say what `--from` shows and that no request stopped by its limit was found. The dry run SHALL NOT read the logs. The end time, the retries, the single success and the end after a manual switch SHALL be as for every other `--at`.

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

#### Scenario: The clock goes back while the limit is waited for

- **WHEN** the clock of the Mac is set back to before the start, and then the limit stops a request
- **THEN** the next read switches

##### Example: A registered switch after the clock went back

- **GIVEN** a registered switch at 100, a at 100%, and a clock that goes back to 20 seconds or 30 minutes before the registration
- **WHEN** the limit of a stops a request, before or after the next look
- **THEN** a look switches to b

##### Example: In a terminal after the clock went back

- **GIVEN** the same in a terminal, and a clock that goes back by 30 seconds, 90 seconds or 30 minutes
- **WHEN** the limit of a stops a request at once or some reads later
- **THEN** `cswap switch` runs once for b

---
### Requirement: An account at 99 is never switched to

`switch-at` SHALL treat `--to` as full from `--at` on, and at the latest from 99.

#### Scenario: Target at 99

- **WHEN** `--at` is 100, `--from` has reached its limit, and `--to` is at 99
- **THEN** `switch-at` exits 3 without switching

---
### Requirement: A registration keeps its version

A LaunchAgent SHALL start the program of the version that registered it until a session of a newer version starts. That session start SHALL put its own version into the LaunchAgent and keep its interval. A session of an older version SHALL leave it alone. When the LaunchAgent of a registered switch or of a queue that goes on is missing, the next session start SHALL bring it back. What 0.7.0 or older registered SHALL go on with its own program ("A registration of an older version still ends").

#### Scenario: Updated in between

- **WHEN** the plugin was updated after the registration and a session starts
- **THEN** the next look runs with the newer version

##### Example: Newer takes over, older does not

- **GIVEN** a LaunchAgent with the program of 0.8.0
- **WHEN** a session of 0.7.9 starts, and then one of 0.10.0
- **THEN** the LaunchAgent has 0.8.0 after the first, and 0.10.0 after the second

##### Example: The interval stays

- **GIVEN** a switch registered with `--interval 45`
- **WHEN** a session of a newer version starts
- **THEN** the LaunchAgent has the newer program and still looks every 45 seconds

---
### Requirement: One switch keeps its options and exit codes

`switch-at --from <account> --to <account> --at <percentage>` SHALL keep its options and exit codes. The percentage SHALL hold exactly as the user named it, also in the last hour before a weekly reset. A 5-hour window that resets within 1 hour, or whose reset is not known, SHALL NOT be a reason to switch.

#### Scenario: The 5-hour window resets soon

- **WHEN** only the 5-hour window has reached the percentage and it resets within 1 hour
- **THEN** nothing is switched

##### Example: Fifty minutes to the reset

- **GIVEN** the 5-hour window of a is at 99% and resets in 50 minutes, and its 7-day window is at 40%
- **WHEN** `switch-at --at 95 --dry-run` runs
- **THEN** it exits 8

##### Example: Its reset is not known

- **GIVEN** the 5-hour window of a is at 99% without a reset time, and its 7-day window is at 40%
- **WHEN** it is compared with 95%
- **THEN** it is no reason to switch

---
### Requirement: Removed options name their replacement

`--account`, `--rules`, `--after-reset`, `--replace`, and a time as `--at` SHALL be refused with one line that names the `queue` command to use instead, with each argument quoted where a shell needs it.

#### Scenario: A plan

- **WHEN** `switch-at` gets the options of a plan
- **THEN** it exits 2 and names the command for the same accounts

##### Example: Two accounts of a plan

- **GIVEN** the options `--account a@example.com --account b@example.com --dry-run`
- **WHEN** `switch-at` runs with them
- **THEN** it exits 2 and names `queue set a@example.com b@example.com --once`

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


<!-- @trace
source: idd-43-unknown-attempts
updated: 2027-01-01
code:
  - Sources/CswapCore/SwitchAtUsage.swift
  - Sources/CswapCore/QueueStore.swift
  - Tests/CswapCoreTests/SwitchResultTests.swift
  - Sources/CswapCore/QueueLook.swift
  - Sources/CswapCore/QueueText.swift
  - Sources/CswapCore/QueueSwitch.swift
  - Tests/CswapCoreTests/SwitchAtStartTests.swift
  - Sources/CswapCore/SwitchAt.swift
  - Tests/CswapCoreTests/SwitchAtQueueTests.swift
-->

---
### Requirement: The time between two reads

Without `--interval`, `switch-at` SHALL wait 10 minutes between two reads while `--from` is more than 15 points below `--at`, 2 minutes from 15 points on, and 1 minute from 5 points on. From `--at` on, while it waits for the limit itself, for the target or for the next attempt, and when the usage of `--from` is not known, it SHALL be 1 minute. With `--background` a look that is not due SHALL end without a read, as for a queue (capability `account-queue`). With `--interval` the named time SHALL hold throughout.

#### Scenario: The time between two reads

- **WHEN** `switch-at` waits
- **THEN** it reads more often the nearer `--from` is to `--at`

##### Example: Without an interval

- **GIVEN** `--at 99`, and a at 50%, 79%, 84%, 93%, 94% and 99% in six reads
- **WHEN** `switch-at` runs in a terminal
- **THEN** the waits are 10, 10, 2, 2 and 1 minutes, and then it switches

##### Example: A registered one in the background

- **GIVEN** `--at 95 --background`, and a at 50%
- **WHEN** launchd starts looks 5 and 10 minutes later, and one at the end time
- **THEN** only the one after 10 minutes reads cswap before the end, and the last one ends the switch
