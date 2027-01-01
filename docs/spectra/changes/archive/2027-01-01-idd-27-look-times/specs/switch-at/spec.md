## MODIFIED Requirements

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
### Requirement: It can outlive the terminal and the session

With `--background`, `switch-at` SHALL check the arguments against the account list, read the list again with the lock, and store the switch as a queue of these two accounts that goes round once, goes on without an answer and asks nothing. It SHALL exit 0 with a line that starts with `registered:`, or with `ended at once:` when the switch was due already. launchd SHALL start one look every `--interval` seconds, 10 seconds at least, or every minute without it. When the switch was made, or can no longer be made, nothing SHALL be left with launchd, also when one of the accounts has a limit of its own. The line SHALL start with `registered:` only when this switch is stored. When it cannot be stored, or launchd refuses it, `switch-at` SHALL exit 9 and nothing SHALL be registered. A `cswap switch` that was tried before that SHALL be named in the output, and SHALL stay in the history and count for 3 minutes when it is not known whether it worked.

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
## ADDED Requirements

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
