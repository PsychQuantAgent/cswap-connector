## MODIFIED Requirements

### Requirement: It can outlive the terminal and the session

With `--background`, `switch-at` SHALL check the arguments against the account list and store the switch as a queue of these two accounts that goes round once, goes on without an answer and asks nothing. It SHALL exit 0 with a line that starts with `registered:`, or with `ended at once:` when the switch was due already. launchd SHALL start one look every `--interval` seconds, 10 seconds at least. When the switch was made, or can no longer be made, nothing SHALL be left with launchd.

#### Scenario: Registered in the background

- **WHEN** `switch-at --from a@example.com --to b@example.com --at 95 --background` is run and a@example.com reaches 95% later
- **THEN** b@example.com is in use, the LaunchAgent is gone, and the next session start reports it

##### Example: It ends with its switch

- **GIVEN** the switch from a to b at 95% is registered
- **WHEN** a background look sees a at 95%
- **THEN** cswap switched once to b, the LaunchAgent is gone, and one report waits

### Requirement: Only one can be registered

`--background` SHALL exit 9 with one line that shows what is there when a queue, or a switch or plan of an older version, has not ended. It SHALL replace one that has ended.

#### Scenario: Second registration

- **WHEN** one is registered and `--background` runs again
- **THEN** it exits 9, and the existing one keeps running unchanged

##### Example: A queue is there already

- **GIVEN** a queue of a and b
- **WHEN** `switch-at --background` runs
- **THEN** it exits 9, names the queue, and the queue is unchanged

### Requirement: A registered switch can be inspected and cancelled

`switch-at --status` SHALL print whether one is registered, its accounts, threshold and end time. When none is registered, it SHALL print how the last one ended, if there was one. `switch-at --cancel` SHALL remove the registered one, but not a queue that `queue set` made. It SHALL exit 9 when launchd does not confirm that the job is gone.

#### Scenario: Cancel

- **WHEN** one is registered and `--cancel` runs
- **THEN** its LaunchAgent is gone, and `--status` prints that nothing is registered

##### Example: Cancelled and gone

- **GIVEN** the switch from a to b is registered
- **WHEN** `--cancel` and then `--status` run
- **THEN** the first prints `cancelled:`, the second `nothing is registered`

### Requirement: Only the user's request starts it

No hook and no MCP tool SHALL start `switch-at` or run `cswap switch`. The `cswap-switch` skill SHALL tell Claude to run `switch-at` only when the user, in the conversation, names the target account and the threshold, and SHALL state that a preview, a note or a high percentage is never a reason to run it. The skill SHALL use `--background` and tell the user how to see its status and cancel it.

#### Scenario: Hooks and MCP tools never switch

- **WHEN** the hook declarations, the hook code and the MCP server are searched
- **THEN** none of them mentions `switch-at` as a command to run or uses `AccountSwitcher`

##### Example: Only two files may switch

- **GIVEN** the sources of the program
- **WHEN** they are searched for the component that switches
- **THEN** only the files for `switch-at` and for the switch of a queue use it

### Requirement: It switches once when the account reaches the threshold

`switch-at` SHALL compare the higher of the `--from` account's 5-hour and 7-day percentages with `--at`. It SHALL NOT count per-model windows, nor a 5-hour window that resets within 1 hour. When the percentage is at or above `--at` and the `--to` account is below it, `switch-at` SHALL run `cswap switch` for `--to`, read the account list again, and exit 0 if `--to` is active. After that it SHALL NOT switch again. It SHALL NOT switch to any other account.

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

### Requirement: The wrapper reports failures for switch-at

When the wrapper script cannot run the binary, it SHALL print one line to stderr and exit 7 for `queue`, `switch-at` and `plan-rules`, and SHALL still exit 0 for every other subcommand. When the binary is missing, these three SHALL start or join the background install and wait for it.

#### Scenario: Binary cannot be installed

- **WHEN** the wrapper runs `queue` or `switch-at` and the binary is missing and cannot be downloaded
- **THEN** it exits 7 with one line on stderr

##### Example: No download

- **GIVEN** no binary, and a release that cannot be downloaded
- **WHEN** the wrapper runs `queue --status`, `switch-at --status` and `plan-rules --status`
- **THEN** each exits 7 with one line on stderr

### Requirement: The end is reported at the next session start

When a registered switch, or a queue that goes round once, has ended, also with `--cancel`, it SHALL leave one report that says when and why it ended. A single switch that was made SHALL be in it with the account and the reason. The report SHALL start with `cswap switch report:` and not with `cswap-connector:`. A new registration SHALL keep a report that has not been shown.

#### Scenario: Cancelled after it ended by itself

- **WHEN** a run has ended by itself and `--cancel` runs before its LaunchAgent is gone
- **THEN** the report of the run is kept and no second one is written

##### Example: One report for one run

- **GIVEN** a report of a run
- **WHEN** the same run writes a second one, and a new run is registered and ends
- **THEN** the next session start has the first report of each run

### Requirement: The status shows the estimate

While a switch is registered, `--status` SHALL show the estimate for the account in use, from the recorded percentages, when there is one. It SHALL NOT call cswap for it.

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

### Requirement: At 100 the limit itself is the threshold

For a single switch, `--at` SHALL accept a percentage from 40 to 99.9, or 100, and nothing else. With `--at 100`, `--from` SHALL count as having reached the threshold only when it shows at least 99% and Claude Code logged the error of a request that this limit stopped. Errors SHALL count from the registration on, also after a restart, or without `--background` from the start of the command. While only the error is missing, a run in a terminal SHALL say what `--from` shows and that no request stopped by its limit was found. The dry run SHALL NOT read the logs. The end time, the retries, the single success and the end after a manual switch SHALL be as for every other `--at`.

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

#### Scenario: Between 99.9 and 100

- **WHEN** `--at` is 99.95
- **THEN** `switch-at` exits 2

### Requirement: A registration keeps its version

A LaunchAgent SHALL start the program of the version that registered it until a session of a newer version starts. That session start SHALL put its own version into the LaunchAgent. A session of an older version SHALL leave it alone. When the LaunchAgent of a registered switch or of a queue that goes on is missing, the next session start SHALL bring it back. What 0.7.0 or older registered SHALL go on with its own program ("A registration of an older version still ends").

#### Scenario: Updated in between

- **WHEN** the plugin was updated after the registration and a session starts
- **THEN** the next look runs with the newer version

##### Example: Newer takes over, older does not

- **GIVEN** a LaunchAgent with the program of 0.8.0
- **WHEN** a session of 0.7.9 starts, and then one of 0.10.0
- **THEN** the LaunchAgent has 0.8.0 after the first, and 0.10.0 after the second

## ADDED Requirements

### Requirement: One switch keeps its options and exit codes

`switch-at --from <account> --to <account> --at <percentage>` SHALL keep its options and exit codes. The percentage SHALL hold exactly as the user named it, also in the last hour before a weekly reset. A 5-hour window that resets within 1 hour SHALL NOT be a reason to switch.

#### Scenario: The 5-hour window resets soon

- **WHEN** only the 5-hour window has reached the percentage and it resets within 1 hour
- **THEN** nothing is switched

##### Example: Fifty minutes to the reset

- **GIVEN** the 5-hour window of a is at 99% and resets in 50 minutes, and its 7-day window is at 40%
- **WHEN** `switch-at --at 95 --dry-run` runs
- **THEN** it exits 8

### Requirement: Removed options name their replacement

`--account`, `--rules`, `--after-reset`, `--replace`, and a time as `--at` SHALL be refused with one line that names the `queue` command to use instead.

#### Scenario: A plan

- **WHEN** `switch-at` gets the options of a plan
- **THEN** it exits 2 and names the command for the same accounts

##### Example: Two accounts of a plan

- **GIVEN** the options `--account a@example.com --account b@example.com --dry-run`
- **WHEN** `switch-at` runs with them
- **THEN** it exits 2 and names `queue set a@example.com b@example.com --once`

### Requirement: A registration of an older version still ends

A switch or plan that an older version registered SHALL run to its end with the program of that version. `switch-at --status` and `--cancel` SHALL reach it through that program, and only if it lies in the plugin's data. Until it ended, no queue SHALL be set.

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
