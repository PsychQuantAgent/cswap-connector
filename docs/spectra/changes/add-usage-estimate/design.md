## Context

The hooks run `cswap list --json` and print a block within a few seconds. A Mac with much use has tens of thousands of log folders, and finding the changed files alone takes about half a second.

## Goals / Non-Goals

**Goals:**

- Show a sudden speed-up soon, before the percentage does.
- Session start stays about as fast as before, and the prompt hook does nothing new.
- Nothing from a conversation leaves the reader.

**Non-Goals:**

- Deciding or proposing a switch from the estimate.
- Counting use from another computer or from claude.ai. It is only noticed when the percentage rises more than expected.
- Estimating per-model windows.

## Decisions

### The unit is the API price

Token kinds and models are weighted by their public API price in dollars. Anthropic does not publish how it weights use for the subscription limits, and the price is a known ratio between them. The calibration absorbs the overall scale. An unknown model gets the price of its family, or of the most recent Opus. Requests in fast mode are left out, because they are billed apart from the limits.

### A request counts once, when it was sent

Claude Code writes the same answer to several records and copies it into resumed sessions, so requests are recognised by a hash of their message id. The log has the time of the answer; the time of the record before it, at most 15 minutes earlier, is taken as the time the request was sent.

### Use is stored per minute for the whole Mac

All sessions follow a switch, so the pace belongs to the Mac and carries over to the account that is active next. Use is credited to an account through the readings: only use between two readings with the same active account is used for its calibration. `cswap run` sessions write to the same logs and are counted with the active account, which can make the estimate too early.

### The logs are read in a process of its own

`usage-update` is started detached by the session start hook, `cswap_usage` and `switch-at --status`. The hook waits for it at most half a second after cswap has answered, and not at all when the last pace is less than ten minutes old. A slow read or a crash cannot hold up a hook or a watcher. One read at a time holds a lock. It goes on where the last one stopped, by file number and offset, and looks back at most 48 hours.

### Kernel regression without the smallest bandwidths

The pace is the Nadaraya–Watson estimate at the end of 24 hours of 5-minute bins, with the bandwidth chosen by generalized cross-validation, both from `StatSwiftNonparametricRegression`. `replay-evaluation` compared it over 28 days with other choices. Errors are relative to the mean use of the predicted period:

| Method | Mean abs. error, 30 min | 60 min | RMSE, 30 min | 60 min | Below 0 |
|---|---|---|---|---|---|
| Kernel, GCV from 5 min on | 0.56 | 0.62 | 0.98 | 1.04 | 0% |
| Kernel, GCV, at most 60 min | 0.56 | 0.62 | 0.98 | 1.04 | 0% |
| **Kernel, GCV from 20 min on** | **0.52** | **0.56** | **0.83** | **0.85** | 0% |
| Kernel, GCV from 30 min on | 0.53 | 0.56 | 0.83 | 0.83 | 0% |
| Local linear, GCV from 7.5 min on | 0.67 | 0.73 | 1.24 | 1.32 | 23% |
| Average since the week began | 0.76 | 0.73 | 1.01 | 0.94 | 0% |

Use in neighbouring bins is correlated, and GCV takes that for signal: without a minimum it always chose 20 minutes or less, so a maximum changes nothing and a minimum helps. With the minimum of 20 minutes it chose exactly that minimum at every moment of the replay, so in effect the bandwidth is fixed at 20 minutes, and GCV could only make it longer. A minimum of 30 minutes predicts the next hour slightly better (by less than 0.03) and reacts more slowly to a speed-up. The minimum was chosen on the same logs it was measured on, from one Mac. With 48 instead of 24 hours of bins the errors are about the same.

### The range is not a promise

The range is the pace plus and minus 3.5 standard errors (`UsagePace.rangeErrors`). The standard error covers the uncertainty of the pace now, not a change of it, so two standard errors would promise too much. The factor was chosen in the replay so that the range contains the use of the next hour about 80% of the time:

| Standard errors | Inside | Above | Below | Inside, first half | Second half |
|---|---|---|---|---|---|
| 2 | 64% | 15% | 20% | 62% | 67% |
| 3 | 77% | 11% | 12% | 76% | 79% |
| **3.5** | **81%** | 9% | 10% | 80% | 83% |
| 4 | 85% | 8% | 7% | 85% | 85% |

The range is wide: its half-width is typically 1.15 times the pace. Then the slow end has no time before the reset, and only the earliest time is shown. When the pace itself reaches the limit after the reset but the fast end before it, the line says "probably not before its reset" with that earliest time. Beyond the next hour the share is not known.

### Calibration uses changes of the percentage

A percentage is only known exactly when it has just changed, so the units per 1% are the use between the first and the last change of a stretch, divided by the rise, over all stretches of the last 8 days. A stretch ends when another account is active, at a reset, or when the percentage falls. The last value of each account is kept for when there are no recent changes. Until two changes were seen the answer is "not enough data yet".

### Nothing that decides sees it

`Reader` hands every account list to a recorder and gets nothing back. The estimate is made in `UsageTracker`, which only the block, the tool and the status use. A test scans the deciding files for its names.

## Risks / Trade-offs

- The first estimate for an account needs two changes of its percentage while it is in use.
- The percentages are recorded only when cswap is read: at session starts, by `cswap_usage`, by `cswap_settings` and by a watcher. Without a watcher, changes are placed halfway between two readings, which can be far apart.
- The prices are in the code and need an update when a new model has another price. A wrong price distorts the pace only when the mix of models changes, because the calibration absorbs the rest.
