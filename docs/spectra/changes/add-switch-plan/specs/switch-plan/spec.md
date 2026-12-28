## Purpose

A plan carries out several account switches that the user agreed to at once: it uses the accounts in the user's order, leaves each at its own condition, skips the ones that are full, and ends.

## ADDED Requirements

### Requirement: A plan is an ordered list of accounts with leave conditions

`switch-at` SHALL accept two or more `--account <email>`, each optionally followed by one `--at` with a percentage from 40 to 99.9 or an ISO 8601 time with an offset. It SHALL accept `--until`, the deadline of the whole plan; with `--dry-run` it defaults to the latest 7-day reset time of the accounts, and with `--background` it is required. It SHALL need one of `--dry-run` and `--background`. It SHALL exit 2 with one line when an argument is wrong, when an account is given twice or is not in `cswap list`, or when a leave time is in the past or not before the deadline. It SHALL exit 4 and name the active account when the first account is not the active one.

#### Scenario: First account is not active

- **WHEN** the first `--account` is `a@example.com` and `b@example.com` is active
- **THEN** nothing is registered, the command exits 4, and its line names `b@example.com`

#### Scenario: The deadline is shown before registration

- **WHEN** `--background` is given without `--until`
- **THEN** it exits 2 and says that `--dry-run` shows the default

### Requirement: Each account has a leave condition

An account with a given percentage SHALL be left at exactly that usage. An account without `--at` SHALL be left at 99, and from one hour before its 7-day reset at 100 instead. The reset time SHALL come from the reading that decides; when it is unknown, the limit is 99. An account with a leave time SHALL be left at that time, or earlier when the condition for no `--at` is met. No `--at` and `--at 99` SHALL be stored and shown differently.

#### Scenario: Last hour before the weekly reset

- **WHEN** an account without `--at` is at 99
- **THEN** it is left 61 minutes before its 7-day reset, and kept 59 minutes before it
- **WHEN** it reaches 100 in that hour
- **THEN** it is left

#### Scenario: The reset passes

- **WHEN** the 7-day window resets while the account is in use
- **THEN** the account stays in use, and it is left at 99 again

#### Scenario: Given percentage

- **WHEN** an account has `--at 99` and reaches 99 in its last hour
- **THEN** it is left

### Requirement: The next account is the first unused one below its limit

When the leave condition of the account in use is met, the plan SHALL switch to the first account in plan order that it has not used yet and whose usage is known and below its own limit. Without a given percentage, that limit is 99. An account whose leave time has passed SHALL NOT be taken. An account that is passed over SHALL stay unused. When no account qualifies, the plan SHALL wait and read again. It SHALL NOT use an account again that it has left, and SHALL NOT leave an account because another one has reset.

#### Scenario: Skipped, reset, used later

- **GIVEN** the plan a, b, c with a at 99, b at 100 and c at 5
- **WHEN** a reaches its limit, later b resets to 0, and later c reaches 99
- **THEN** the plan switches to c, stays on c when b resets, and then switches to b

#### Scenario: Everything is full

- **WHEN** the account in use is at its limit and every unused account is full
- **THEN** the plan waits, and switches at the first read after one of them has reset

#### Scenario: Unreadable usage

- **WHEN** the account in use is at its limit, b is unreadable and c is at 5
- **THEN** the plan switches to c, and b stays unused
- **WHEN** c is full instead
- **THEN** the plan waits and reads again

#### Scenario: Leave time

- **WHEN** the leave condition of the account in use is a time and its usage stays below 99
- **THEN** the plan leaves it at the first check at or after that time, and not before

#### Scenario: Full before its leave time

- **WHEN** the account in use has a leave time and reaches 99 before then, more than an hour before its 7-day reset
- **THEN** the plan leaves it at once

### Requirement: Only readings decide

A decision SHALL use only the plan, its stored progress, the usage and reset times that cswap reports, and the current time. No projection SHALL decide a switch.

#### Scenario: Stale usage of the account in use

- **WHEN** the usage of the account in use is not known and no leave time has come
- **THEN** the plan does not switch

### Requirement: A plan ends in one of four ways

A plan SHALL end when it has switched to its last unused account, when its deadline has passed, when an account is active that it did not put there, or with `--cancel`, and in no other way. It SHALL NOT switch back after a manual switch. A reading without an active account is not a manual switch.

#### Scenario: Manual switch

- **WHEN** the plan put b in use and c is active, and the plan did not try to switch to c
- **THEN** the plan ends and runs no further switch

#### Scenario: Manual switch to an account that a failed attempt did not reach

- **WHEN** `cswap switch` to b ended with an error, a later reading shows a still active, and then b is active
- **THEN** the plan ends, because that attempt can no longer have worked

#### Scenario: Attempt with an open outcome

- **WHEN** `cswap switch` to b timed out, was cut off by a crash, or was not followed by a reading, and then b is active
- **THEN** the plan takes it as its own switch and goes on

#### Scenario: Last account

- **WHEN** the plan has switched to the only account it had not used
- **THEN** it ends, and that account stays in use

### Requirement: A failed switch does not end a plan

When `cswap switch` did not make the account active, the plan SHALL decide again with a new reading, but SHALL NOT run `cswap switch` again before a wait has passed: 1 minute after the first failure, then 2, 5, and 10 minutes after each later one. The wait SHALL hold for every account, SHALL survive a restart, and SHALL start over after a switch that worked.

#### Scenario: Failure followed by a success

- **WHEN** two switches fail and the third works
- **THEN** the plan goes on with the new account and records three attempts for that switch

### Requirement: Progress survives a restart and a crash

The plan SHALL store each attempt before it runs `cswap switch`, and each result after it. When it starts again, it SHALL continue with the stored progress of the same plan. When a stored attempt turns out to have worked, it SHALL record that switch, not repeat it, and not treat it as a manual one. After a crash during a switch it SHALL NOT start another switch within the time one switch may take. It SHALL NOT switch when the attempt cannot be stored.

#### Scenario: Crash after the switch

- **WHEN** the watcher stops after `cswap switch` worked and before the result was stored, and starts again
- **THEN** the plan continues with the new account, and `cswap switch` is not run again for it

#### Scenario: Crash after the end

- **WHEN** the watcher stops after the plan ended and before its LaunchAgent was removed, and starts again
- **THEN** it removes the LaunchAgent and makes no switch

### Requirement: A dry run shows the full plan

`--dry-run` SHALL print the deadline and every account with its usage now and its leave condition, and SHALL say what the plan would do now. It SHALL NOT switch or register anything.

#### Scenario: Next account is full

- **WHEN** a is at 99, b at 100 and c at 5
- **THEN** the last line says that it would switch to c now, skipping b at 100%

### Requirement: The status shows every account of a plan

`--status` SHALL show the current step and, for each account, whether it is in use, was used, was skipped, or was not used yet, with its leave condition. For an account that was not used, it SHALL also show what the last reading said: full, unreadable, its leave time has passed, or free. It SHALL show the same after the plan has ended, until something else is registered.

#### Scenario: One switch done, one account skipped

- **WHEN** the plan a, b, c switched from a to c because b was full
- **THEN** the status shows step 2 of 3, a as used, b as skipped with its usage then, and c as in use
