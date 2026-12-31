## Purpose

`switch-at` carries out one account switch that the user agreed to in advance: when the named active account reaches a named usage, it switches to one named account and ends. It can run in a terminal, or outside any session as a one-shot LaunchAgent.

## ADDED Requirements

### Requirement: Arguments are checked before watching starts

`switch-at` SHALL require `--from`, `--to` and `--at`, and SHALL accept `--until`, `--interval`, and one of `--dry-run` and `--background`. It SHALL print one line to stderr and exit 2, without switching, when an argument is missing, unknown, repeated or invalid. `--at` SHALL be from 40 to 99.9. `--interval` SHALL be from 1 to 3600 seconds and defaults to 60. `--until` SHALL be an ISO 8601 time with an offset, in the future; it defaults to the 7-day reset time of the `--from` account read at the start.

#### Scenario: Invalid arguments

- **WHEN** `switch-at` starts with one of the arguments below
- **THEN** it exits 2 with one line that names the problem, and never runs `cswap switch`

##### Example: rejected arguments

| Argument | Reason |
| --- | --- |
| `--to` equal to `--from` | same account |
| `--to nobody@example.com` | not in `cswap list` |
| `--at 39` or `--at 100` | outside 40 to 99.9 |
| `--until 2026-12-28T14:00:00` | no offset |
| `--until` one hour ago | in the past |

### Requirement: It switches once when the account reaches the threshold

`switch-at` SHALL compare the higher of the `--from` account's 5-hour and 7-day percentages with `--at`, and SHALL NOT count per-model windows. When the percentage is at or above `--at` and the `--to` account is below it, `switch-at` SHALL run `cswap switch` for `--to`, read the account list again, and exit 0 if `--to` is active. After that it SHALL NOT switch again. It SHALL NOT switch to any other account.

#### Scenario: Threshold reached

- **WHEN** `--at` is 99, the `--from` account goes from 98 to 99, and the `--to` account is at 5
- **THEN** `cswap switch` runs once for `--to`, and `switch-at` exits 0 when `--to` is active

#### Scenario: Account without a 5-hour window

- **WHEN** the `--from` account reports only a 7-day window at 99 and a per-model window at 100
- **THEN** its usage is 99

### Requirement: A failed switch is tried again

When the account list does not show `--to` as active after `cswap switch` ran, `switch-at` SHALL log the failure and decide again at the next read, with the same checks as before the first attempt. When that read shows `--to` as active, it SHALL exit 0 without switching again. When `--until` passes after one or more failed attempts, also during a read, it SHALL exit 6.

#### Scenario: Failure followed by a success

- **WHEN** the first `cswap switch` fails and `--from` is still active and above the threshold at the next read
- **THEN** `cswap switch` runs a second time, and `switch-at` exits 0 when `--to` is active

#### Scenario: Attempt that worked after all

- **WHEN** `cswap switch` timed out and the next read shows `--to` as active
- **THEN** `switch-at` exits 0 and does not run `cswap switch` again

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

### Requirement: An unknown target is waited for

When `--from` has reached `--at` and the usage of `--to` is unknown or outdated, `switch-at` SHALL log once that it is waiting and SHALL keep polling. It SHALL NOT switch until the usage of `--to` is known and below `--at`.

#### Scenario: Target becomes readable

- **WHEN** `--from` is at 99, the usage of `--to` is unknown in two polls, and the third shows it at 5
- **THEN** `switch-at` logs the wait once and switches on the third poll

### Requirement: Failed and stale readings never cause a switch

`switch-at` SHALL keep polling when a read fails, when no account is active, when the `--from` account's `usageStatus` is not `ok`, or when a counted window's reset time has passed. It SHALL ignore `lastGoodUsage` when it compares usage. When the first read fails, it SHALL try 3 times in total and then exit 7.

#### Scenario: Stale reading above the threshold

- **WHEN** `usageStatus` is `unavailable` and `lastGoodUsage` shows 100
- **THEN** `switch-at` keeps polling and does not switch

#### Scenario: Reads fail for a while

- **WHEN** two polls fail and the third shows `--from` at 99
- **THEN** `switch-at` switches on the third poll

### Requirement: Progress and outcome are printed as they happen

`switch-at` SHALL print a line when it starts, a line each time the usage or the read status changes, and a last line that states the outcome. Each line SHALL be written immediately, without buffering.

#### Scenario: Unchanged usage

- **WHEN** three polls in a row return the same percentages
- **THEN** one usage line is printed

### Requirement: Dry run reports one decision

With `--dry-run`, `switch-at` SHALL read the list once, print what it would do now, and exit without running `cswap switch`. It SHALL exit 0 when it would switch, 8 when it would keep waiting, and otherwise with the code of the matching outcome.

#### Scenario: Dry run at the threshold

- **WHEN** `--from` is at 99, `--to` is at 5 and `--dry-run` is given
- **THEN** the last line starts with `would switch:` and `cswap switch` is not run

### Requirement: It can outlive the terminal and the session

With `--background`, `switch-at` SHALL check the arguments against the account list, register one LaunchAgent for the current user that runs the same switch, and return after launchd reports it running. The LaunchAgent SHALL contain `--until` as an absolute time and a `PATH` that finds `cswap`. launchd SHALL start it again at login and after a crash. When the run ends for any other reason, it SHALL remove its LaunchAgent.

#### Scenario: Login after a restart

- **WHEN** the Mac restarts while a switch is registered and the user logs in
- **THEN** the run continues with the same accounts, threshold and end time

#### Scenario: The run ends

- **WHEN** a registered run switches, or stops without switching
- **THEN** no LaunchAgent file or launchd job is left, and the log keeps the outcome

### Requirement: Only one can be registered

`--background` SHALL exit 9 with one line that shows the existing registration when one has not ended. It SHALL replace one that has ended. When several run at the same time, one SHALL register and the others SHALL report it.

#### Scenario: Second registration

- **WHEN** one is registered and `--background` runs again
- **THEN** it exits 9, and the existing one keeps running unchanged

### Requirement: A registered switch can be inspected and cancelled

`switch-at --status` SHALL print whether one is registered, its accounts, threshold and end time, and the last log line. When none is registered, it SHALL print how the last one ended, if there was one. `switch-at --cancel` SHALL stop and remove the registered one. It SHALL report success only when launchd confirms that the job is gone, and SHALL exit 9 otherwise.

#### Scenario: Cancel

- **WHEN** one is registered and `--cancel` runs
- **THEN** its LaunchAgent file and launchd job are gone, and `--status` prints that nothing is registered

### Requirement: Only the user's request starts it

No hook and no MCP tool SHALL start `switch-at` or run `cswap switch`. The `cswap-switch` skill SHALL tell Claude to run `switch-at` only when the user, in the conversation, names the target account and the threshold, and SHALL state that a preview, a note or a high percentage is never a reason to run it. The skill SHALL use `--background` and tell the user how to see its status and cancel it.

#### Scenario: Hooks and MCP server stay read-only

- **WHEN** the hook declarations, the hook code and the MCP server are searched
- **THEN** none of them mentions `switch-at` as a command to run or uses `AccountSwitcher`

### Requirement: The wrapper reports failures for switch-at

When the wrapper script cannot run the binary, it SHALL print one line to stderr and exit 7 for `switch-at`, and SHALL still exit 0 for every other subcommand. When the binary is missing, `switch-at` SHALL start or join the background install and wait for it.

#### Scenario: Binary cannot be installed

- **WHEN** the wrapper runs `switch-at` and the binary is missing and cannot be downloaded
- **THEN** it exits 7 with one line on stderr
