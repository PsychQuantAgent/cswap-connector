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
