## MODIFIED Requirements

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

### Requirement: Named rule sets

A plan SHALL accept `--rules use-what-expires-first`, the default, and `--rules use-everything-up`. Under the first, an account without `--at` SHALL be left at 99, and from one hour before its 7-day reset at 100 instead. Under the second, it SHALL be left at 100. 100 SHALL be met only as "100% means that the limit was reached" says. Under both, it SHALL be left at its 7-day reset at the latest, and an account SHALL count as full from its given percentage on, at the latest from 99, when it would be taken.

#### Scenario: Use everything up

- **WHEN** the account in use shows 99 or 100 under `use-everything-up`
- **THEN** it stays in use until its limit stops a request or it resets
- **WHEN** the next account is at 99
- **THEN** it is passed over

## ADDED Requirements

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

### Requirement: The logs are read only when needed

Only a running switch or plan SHALL read the logs for limit errors, and only while the limit is 100, the account shows 99 or more, and no error of this account is known yet. After its first look it SHALL read only what was added. It SHALL keep nothing from the logs but the resets that the errors name, and in memory how far each file was read. After it has found an error, it SHALL read the accounts again before it switches.

#### Scenario: Switched by hand during a look

- **WHEN** the user switches by hand while the logs are read, and the look finds an error of the account used before
- **THEN** the plan ends without a switch

#### Scenario: Below the limit

- **WHEN** the account in use shows 98
- **THEN** no session log is read for limit errors

### Requirement: The status tells a shown 100% from a reached one

While only a limit error is missing before the account in use is left, `--status` and the log SHALL say what the account shows and that no request stopped by its limit was found. The dry run SHALL say what 100% means, and when an account can be left at 100, that at least one request fails before the switch and the user has to continue that session.

#### Scenario: Status at a shown 100%

- **WHEN** the account in use shows 100, no request was stopped, and the user runs `--status`
- **THEN** its line says that it shows 100% but no request stopped by its limit was found yet
