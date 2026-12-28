## ADDED Requirements

### Requirement: One switch keeps its options and exit codes

`switch-at --from <account> --to <account> --at <percentage>` SHALL run as a queue of these two accounts that goes round once, goes on without an answer and asks nothing. Its options, output and exit codes SHALL stay. A 5-hour window that resets within 1 hour SHALL NOT be a reason to switch.

#### Scenario: Registered in the background

- **WHEN** `switch-at --from a@example.com --to b@example.com --at 95 --background` is run and a@example.com reaches 95%
- **THEN** b@example.com is in use, the LaunchAgent is gone, and the next session start reports it

### Requirement: Removed options name their replacement

`--account`, `--rules`, `--after-reset`, `--replace`, a time as `--at`, and the command `plan-rules` SHALL be refused with one line that names the `queue` command to use instead.

#### Scenario: A plan

- **WHEN** `switch-at --account a@example.com --account b@example.com --dry-run` is run
- **THEN** it exits 2 and names `queue set a@example.com b@example.com --once`

### Requirement: A registration of an older version still ends

A switch or plan that an older version registered SHALL run to its end with the program of that version. `switch-at --status` and `--cancel` SHALL reach it through that program, and only if it lies in the plugin's data. Until it ended, no queue SHALL be set.

#### Scenario: Updated while a plan runs

- **WHEN** 0.7.0 registered a plan and the plugin was updated
- **THEN** the plan goes on, `--status` shows it, `--cancel` ends it, and `queue set` is refused with a line that says so
