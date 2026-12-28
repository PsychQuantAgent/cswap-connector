# switch-plan Specification

## Purpose

A plan carries out several account switches that the user agreed to at once: it uses the accounts in the user's order, leaves each at its own condition, skips the ones that are full, and ends.

## Requirements

### Requirement: A plan is an ordered list of accounts with leave conditions

`switch-at` SHALL accept two or more `--account <email>`, each optionally followed by one `--at` with a percentage from 40 to 99.9 or an ISO 8601 time with an offset. It SHALL accept `--until`, the deadline of the whole plan; with `--dry-run` it defaults to the latest 7-day reset time of the accounts, and with `--background` it is required. It SHALL need one of `--dry-run` and `--background`. It SHALL exit 2 with one line when an argument is wrong, when an account is given twice or is not in `cswap list`, or when a leave time is in the past or not before the deadline. It SHALL exit 4 and name the active account when the first account is not the active one.

#### Scenario: First account is not active

- **WHEN** the first `--account` is `a@example.com` and `b@example.com` is active
- **THEN** nothing is registered, the command exits 4, and its line names `b@example.com`

#### Scenario: The deadline is shown before registration

- **WHEN** `--background` is given without `--until`
- **THEN** it exits 2 and says that `--dry-run` shows the default

---
### Requirement: Each account has a leave condition

`--at` SHALL accept a percentage from 40 to 99.9, or 100. An account with a given percentage SHALL be left at exactly that usage, also over its 7-day reset. An account with a given time SHALL be left at that time, or earlier at 99, and from one hour before its 7-day reset at 100 instead. An account without `--at` SHALL follow the rule set of the plan. 100 SHALL be met only as "100% means that the limit was reached" says. The reset time for the last hour SHALL come from the reading that decides; when it is unknown, the limit is 99. No `--at` and `--at 99` SHALL be stored and shown differently. A rule SHALL hold only while its account is in use.

#### Scenario: Last hour before the weekly reset

- **WHEN** an account without `--at` is at 99 under `use-what-expires-first`
- **THEN** it is left 61 minutes before its 7-day reset, and kept 59 minutes before it
- **WHEN** its limit stops a request in that hour
- **THEN** it is left

#### Scenario: Given percentage

- **WHEN** an account has `--at 95`, and its 7-day window resets while it is in use at 50
- **THEN** it stays in use until it reaches 95

#### Scenario: Given 100

- **WHEN** an account has `--at 100`, shows 100, and its 7-day window resets before its limit stops a request
- **THEN** it stays in use until its limit stops a request

---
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

---
### Requirement: Only readings decide

A decision SHALL use only the plan, its stored progress, the usage and reset times that cswap reports, and the current time. No projection SHALL decide a switch.

#### Scenario: Stale usage of the account in use

- **WHEN** the usage of the account in use is not known and no leave time has come
- **THEN** the plan does not switch

---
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

---
### Requirement: A failed switch does not end a plan

When `cswap switch` did not make the account active, the plan SHALL decide again with a new reading, but SHALL NOT run `cswap switch` again before a wait has passed: 1 minute after the first failure, then 2, 5, and 10 minutes after each later one. The wait SHALL hold for every account, SHALL survive a restart, and SHALL start over after a switch that worked.

#### Scenario: Failure followed by a success

- **WHEN** two switches fail and the third works
- **THEN** the plan goes on with the new account and records three attempts for that switch

---
### Requirement: Progress survives a restart and a crash

The plan SHALL store each attempt before it runs `cswap switch`, and each result after it. When it starts again, it SHALL continue with the stored progress of the same plan. When a stored attempt turns out to have worked, it SHALL record that switch, not repeat it, and not treat it as a manual one. After a crash during a switch it SHALL NOT start another switch within the time one switch may take. It SHALL NOT switch when the attempt cannot be stored.

#### Scenario: Crash after the switch

- **WHEN** the watcher stops after `cswap switch` worked and before the result was stored, and starts again
- **THEN** the plan continues with the new account, and `cswap switch` is not run again for it

#### Scenario: Crash after the end

- **WHEN** the watcher stops after the plan ended and before its LaunchAgent was removed, and starts again
- **THEN** it removes the LaunchAgent and makes no switch

---
### Requirement: A dry run shows the full plan

`--dry-run` SHALL print the deadline and every account with its usage now and its leave condition, and SHALL say what the plan would do now. It SHALL NOT switch or register anything.

#### Scenario: Next account is full

- **WHEN** a is at 99, b at 100 and c at 5
- **THEN** the last line says that it would switch to c now, skipping b at 100%

---
### Requirement: The status shows every account of a plan

`--status` SHALL show the current step and, for each account, whether it is in use, was used, was skipped, or was not used yet, with its leave condition. For an account that was not used, it SHALL also show what the last reading said: full, unreadable, its leave time has passed, or free. It SHALL show the same after the plan has ended, until something else is registered.

#### Scenario: One switch done, one account skipped

- **WHEN** the plan a, b, c switched from a to c because b was full
- **THEN** the status shows step 2 of 3, a as used, b as skipped with its usage then, and c as in use

---
### Requirement: Named rule sets

A plan SHALL accept `--rules use-what-expires-first`, the default, and `--rules use-everything-up`. Under the first, an account without `--at` SHALL be left at 99, and from one hour before its 7-day reset at 100 instead. Under the second, it SHALL be left at 100. 100 SHALL be met only as "100% means that the limit was reached" says. Under both, it SHALL be left at its 7-day reset at the latest, and an account SHALL count as full from its given percentage on, at the latest from 99, when it would be taken.

#### Scenario: Use everything up

- **WHEN** the account in use shows 99 or 100 under `use-everything-up`
- **THEN** it stays in use until its limit stops a request or it resets
- **WHEN** the next account is at 99
- **THEN** it is passed over

---
### Requirement: An account is left at its own reset

The plan SHALL store the 7-day reset time of the account in use while that time is ahead, and SHALL leave the account at the first reading at or after it. A reset time that moves before it has passed SHALL be followed. When it is unknown, the first reading that has one SHALL set it. A reset before the account was taken SHALL NOT count. While no other account can be taken, the plan SHALL stay on the account in use, also at its reset.

#### Scenario: Reset below the limit

- **WHEN** the account in use reaches its reset at 50
- **THEN** the plan switches once to the next free account

#### Scenario: Limit before the reset

- **WHEN** the account in use meets its limit and is left before its reset
- **THEN** its reset later causes no switch

#### Scenario: Reset during sleep

- **WHEN** the reset passes while the Mac sleeps or cswap cannot be read
- **THEN** the plan decides at the next reading, on the state shown then

#### Scenario: All others are full

- **WHEN** the account in use resets and every other account is full
- **THEN** the plan stays, and switches when one of them is free

---
### Requirement: The user chooses what a reset before the turn does

Each `--account` SHALL accept `--after-reset keep` or `--after-reset end`. An account with `end` that has reset before its turn SHALL be taken after the unused accounts that were not moved; several moved accounts SHALL follow the order of their resets. Every other account SHALL keep its place.

#### Scenario: Moved to the end

- **GIVEN** the plan a, b, c with `end` for b
- **WHEN** b resets while a is in use, and a is then left
- **THEN** the plan switches to c

---
### Requirement: A dry run shows what the user needs to decide

`--dry-run` SHALL show the end time, the rule set, and for each account its usage, 7-day reset, leave condition and choice after a reset. It SHALL list, with their reset times, the accounts without a choice that will or may reset before their turn. It SHALL show what each account can lose at most, and another order when that can save more quota. It SHALL show the result of each route R1 to R10 for this plan, and what the plan does not cover. Comparisons SHALL use only reported usage and reset times.

#### Scenario: Reset before the turn

- **GIVEN** the plan a, b, c, and c resets before a must be left
- **WHEN** no choice is given for c
- **THEN** c is listed with its reset time as a question for the user

---
### Requirement: A better order is only asked about

The program SHALL NOT change the accounts or the order of a plan. When an unused account without a choice has reset and its new window is reported, the watcher SHALL compare the confirmed order with one by the soonest reset, once per reset. If that one can save more quota, it SHALL store one question that shows both orders and what each can lose. The plan SHALL go on unchanged.

#### Scenario: No answer

- **WHEN** a question is stored and the user does not answer it
- **THEN** the plan goes on in the confirmed order and the same reset raises no second question

---
### Requirement: An agreed plan replaces the running one in one step

With `--replace`, a plan SHALL take the place of the running plan. It SHALL start with the account in use and SHALL NOT contain another account that the running plan, or one that it replaced, has used. If the new plan is refused or cannot be registered, the running plan SHALL go on from where it was, and the message SHALL say so. Two watchers SHALL NOT run at the same time.

#### Scenario: launchd refuses the new plan

- **WHEN** the new plan cannot be started
- **THEN** the old plan is started again with its progress, and the command exits 9

#### Scenario: A switch is in progress

- **WHEN** the running plan has started a switch and not stored its result
- **THEN** it is not replaced

---
### Requirement: 100% means that the limit was reached

Where the limit of the account in use is 100, the plan SHALL leave the account only when one of its windows, the 5-hour or the 7-day window, meets both conditions: cswap reports it at 99 or more, and Claude Code logged an error of the same limit with the same reset. The session limit belongs to the 5-hour window and the weekly limit to the 7-day window. The resets SHALL count as the same up to 60 seconds apart.

An error SHALL be a record in a session log under `CLAUDE_CONFIG_DIR`, or `~/.claude`, whose own fields are `isApiErrorMessage: true`, `error: "rate_limit"` and `apiErrorStatus: 429`, and whose text begins with `You've hit your weekly limit · resets` or `You've hit your session limit · resets` and a time with its time zone. A time without a year or a date SHALL be the next one after the error. No other limit and no other record SHALL count.

An error SHALL count until the reset it names. An error from before the account came into use SHALL NOT count, and neither SHALL one from the first two minutes after a switch of the plan. For the first account of a plan, errors SHALL count from the start of the plan, and stay known when the plan is replaced on the same account. When the logs cannot be read, the account SHALL stay in use. The reset and the end time SHALL apply in every case.

#### Scenario: Shown but not reached

- **WHEN** the account in use shows 100 and no request was stopped by its limit
- **THEN** it stays in use until its reset

#### Scenario: Reached

- **WHEN** the account in use shows 99 or 100 and its limit stops a request
- **THEN** the plan switches once, at the next reading

#### Scenario: The next account resets at the same time

- **GIVEN** the accounts a and b with the same 7-day reset
- **WHEN** a is left, and a session that still has its login logs another error 25 seconds later
- **THEN** b is not left because of it, also when b shows 100 later

#### Scenario: No free account

- **WHEN** the limit stops a request while every other account is full, and one of them becomes free later
- **THEN** the plan switches to it without another error

---
### Requirement: The logs are read only when needed

Only a running switch or plan SHALL read the logs for limit errors, and only while the limit is 100, the account shows 99 or more, and no error of this account is known yet. After its first look it SHALL read only what was added. It SHALL keep nothing from the logs but the resets that the errors name, and in memory how far each file was read. After it has found an error, it SHALL read the accounts again before it switches.

#### Scenario: Switched by hand during a look

- **WHEN** the user switches by hand while the logs are read, and the look finds an error of the account used before
- **THEN** the plan ends without a switch

#### Scenario: Below the limit

- **WHEN** the account in use shows 98
- **THEN** no session log is read for limit errors

---
### Requirement: The status tells a shown 100% from a reached one

While only a limit error is missing before the account in use is left, `--status` and the log SHALL say what the account shows and that no request stopped by its limit was found. The dry run SHALL say what 100% means, and when an account can be left at 100, that at least one request fails before the switch and that the session it stops is told to go on a few minutes after the switch.

#### Scenario: Status at a shown 100%

- **WHEN** the account in use shows 100, no request was stopped, and the user runs `--status`
- **THEN** its line says that it shows 100% but no request stopped by its limit was found yet
