# session-usage-context Specification

## Purpose

At the start of every session, and again after `/clear`, compaction, resume or fork, cswap-connector adds a short block to Claude's context that lists each cswap account's remaining quota, so Claude can plan around quota before spending it.

## Requirements

### Requirement: SessionStart injects the cswap accounts block

The plugin SHALL register a SessionStart command hook for the sources `startup`, `resume`, `clear`, `compact` and `fork`. On success it SHALL output `hookSpecificOutput.additionalContext` containing a block that starts with the line `cswap accounts` and has one line per account in cswap's order.

#### Scenario: Accounts block lists every account

- **WHEN** a session starts and `cswap list --json` returns three accounts with `usageStatus` `ok`
- **THEN** the additional context starts with `cswap accounts` and contains three account lines

##### Example: one line per account

- **GIVEN** account 3 `c@example.com` is active, plan `Ultra`, no `fiveHour` window, `sevenDay` 85.0 % resetting 2026-11-25T03:00:00Z, scoped `Fable` 100.0 % resetting 2026-11-25T03:00:00Z, and the machine's time zone is Asia/Taipei
- **WHEN** the block is rendered
- **THEN** the line for account 3 reads `* 3 c@example.com (active) · Ultra · 7d 85% (resets 11-25 11:00) · Fable 100% (resets 11-25 11:00)`

---
### Requirement: Account lines show only windows the account has

Each account line SHALL include a window only when cswap reports it. A window whose `pct` is null SHALL be shown as `n/a`. An account without a `fiveHour` window SHALL NOT show a 5-hour entry.

#### Scenario: Ultra account without a 5-hour window

- **WHEN** an account's `usage` has no `fiveHour` key
- **THEN** its line contains no `5h` entry

---
### Requirement: Stale or unavailable usage is labelled

When an account's `usageStatus` is not `ok`, its line SHALL use `lastGoodUsage` and append `(as of N min ago)`, where N is `lastGoodAgeSeconds` divided by 60 and rounded down. When `lastGoodUsage` is absent, the line SHALL show `usage unavailable (<usageError>)`, with `unknown` when `usageError` is absent.

#### Scenario: Stale reading is not shown as fresh

- **WHEN** an account has `usageStatus` `unavailable`, `lastGoodUsage` present and `lastGoodAgeSeconds` 754
- **THEN** its line ends with `(as of 12 min ago)`

---
### Requirement: SessionStart fails open

On any reader failure the hook SHALL output only the line `cswap-connector: <reader message>` as additional context, SHALL exit with code 0, and SHALL NOT delay the session beyond its 8-second hook timeout.

#### Scenario: cswap missing

- **WHEN** a session starts on a machine without cswap
- **THEN** the additional context is exactly `cswap-connector: cswap not found; install claude-swap to see account usage`

---
### Requirement: SessionStart hands over reports of ended runs

After the accounts block, or after the line that replaces it when cswap cannot be read, the SessionStart hook SHALL add each report of a `switch-at` or of a queue that goes round once, when it has ended, and ask Claude to tell the user. Each report SHALL be shown at one session start only.

#### Scenario: Two sessions start

- **WHEN** a queue that goes round once has ended and two sessions start
- **THEN** one of them gets the report

##### Example: Only the first one

- **GIVEN** a report that the queue ended
- **WHEN** two sessions start one after the other
- **THEN** the first has the report after its accounts, and the second has only the accounts

---
### Requirement: The block shows the estimate

The accounts block SHALL have a line below the active account that starts with `estimate:`, when the usage of that account could be read. Every failure of the estimate SHALL only leave the line out.

#### Scenario: The active account cannot be read

- **WHEN** cswap has no usage for the active account
- **THEN** no estimate is shown, also not one of the account that was active before

---
### Requirement: SessionStart tells the state of the queue

When there is a queue, the SessionStart hook SHALL add its order, the next account, whether it is paused and why, and an open question, after the accounts block. It SHALL NOT mark a question as asked.

#### Scenario: An open question

- **WHEN** a question was shown in one session and a new session starts
- **THEN** Claude knows the question in the new session, and that the user may not have seen it

##### Example: A new session knows the open question

- **GIVEN** a queue of a and b with an open question
- **WHEN** a session starts
- **THEN** the context has the accounts block, the order and the question

#### Scenario: No queue

- **WHEN** there is no queue
- **THEN** the context is the same as before

##### Example: Nothing is added

- **GIVEN** no queue
- **WHEN** a session starts
- **THEN** the context has no line about a queue
