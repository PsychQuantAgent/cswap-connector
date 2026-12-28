# usage-estimate Specification

## Purpose

An estimate, for display only, of when the account in use reaches its limit, from the recent pace of use on this Mac.

## Requirements

### Requirement: Use is read from the local session logs

The connector SHALL take the time, model and token counts of each request from Claude Code's session logs under `CLAUDE_CONFIG_DIR`, or `~/.claude`. It SHALL weight token kinds and models into one unit. Requests in fast mode SHALL NOT count, because they are billed apart from the limits. Each read SHALL go on where the last one stopped.

#### Scenario: A line is still being written

- **WHEN** the last line of a log has no end yet
- **THEN** it is read the next time, once, when it is complete

---
### Requirement: A request is counted once

A request SHALL count once, at the time it was sent, also when several records or several files contain it.

#### Scenario: A resumed session

- **WHEN** a new log starts with a copy of an older session
- **THEN** the use does not change

---
### Requirement: Percentages are recorded when cswap is read

Whenever the account list of cswap is read, the connector SHALL record the 5-hour and 7-day percentages and reset times of the active account, with the time at which cswap measured them. An unavailable reading SHALL NOT be recorded.

#### Scenario: Nothing has changed

- **WHEN** a reading has the same values as the one before
- **THEN** only the time of the last reading changes

---
### Requirement: The pace comes from kernel regression

The pace SHALL be the Nadaraya–Watson estimate at the present moment over bins of use, where bins without requests count as zero, with a bandwidth chosen by generalized cross-validation. Both SHALL come from `StatSwiftNonparametricRegression`; the connector SHALL NOT contain a copy of either method.

#### Scenario: Use speeds up

- **WHEN** the use of the last half hour is five times that of the hours before
- **THEN** the estimated time to the limit is less than half of what it was

---
### Requirement: Units are calibrated per account and window

The units that equal 1% SHALL come from the use between changes of the percentage while the account stayed active, separately for the 5-hour and the 7-day window. A reset or another active account SHALL start over. The last known value of an account SHALL be used when recent readings give none.

#### Scenario: A switch in between

- **WHEN** another account was active between two readings of an account
- **THEN** the use between them does not count for its calibration

---
### Requirement: The estimate is a time, a range or a reason

For each window of the active account the estimate SHALL say one of: about when it reaches 100%, with a range from the standard error of the pace; not before its reset; probably not before its reset, with the earliest time, when only the fast end of the range reaches 100% before it; full; or not enough data yet. It SHALL call itself an estimate. When the percentage rose at least 2 points more within three hours than the use on this Mac explains, it SHALL say that it is probably too late.

#### Scenario: The reset comes first

- **WHEN** the limit would be reached after the reset
- **THEN** it says that the limit is not reached before the reset

#### Scenario: Only a faster pace reaches the limit in time

- **WHEN** the pace reaches 100% after the reset and the fast end of the range before it
- **THEN** it says that the limit is probably not reached before the reset, and gives the earliest time

#### Scenario: Use on another computer

- **WHEN** the percentage rises by 10 points while this Mac explains 2
- **THEN** it says that the estimate is probably too late

---
### Requirement: Reading the logs does not hold up a session

The logs SHALL be read by a separate process. The session start hook SHALL wait for it at most half a second after cswap has answered, and SHALL NOT wait when the last estimate of the pace is less than ten minutes old. The prompt hook SHALL NOT read logs or estimates.

#### Scenario: The first read takes long

- **WHEN** the logs were never read and the first read takes several seconds
- **THEN** the session starts with "not enough data yet", and the read goes on

---
### Requirement: Only times and numbers are stored

The connector SHALL store only use per minute, file numbers and offsets, hashes of request ids with their times, the recorded percentages with the account they belong to, the pace and the calibration. Prompt text, replies, tool output, project names and file paths SHALL NOT be stored, printed or sent.

#### Scenario: Stored files

- **WHEN** a log of a project was read
- **THEN** no stored file contains its text, its path or its project name

---
### Requirement: The estimate never decides

No code that decides or carries out a switch SHALL use the estimate, the pace or the recorded use.

#### Scenario: A queue goes on without an answer

- **WHEN** the estimate says that the account is full soon
- **THEN** the background look still switches only by the percentages and reset times that cswap reports

##### Example: What decides does not know the estimate

- **GIVEN** the sources of the queue and of `switch-at`
- **WHEN** they are searched for the estimate, the pace and the recorded use
- **THEN** none of them uses one
