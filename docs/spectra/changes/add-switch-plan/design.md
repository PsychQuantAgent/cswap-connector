## Context

`add-switch-at` built a watcher for one agreed switch: a pure decision function, one component that runs `cswap switch`, and a LaunchAgent with a registration lock. A plan needs the same parts, several times in a row, and has to remember where it is.

## Goals / Non-Goals

**Goals:**

- One plan, one confirmation, one background watcher that removes itself.
- No switch is made twice, and the plan never takes its own switch for a manual one, also after a crash.

**Non-Goals:**

- Choosing or ordering accounts in the binary. The order comes from the user; the skill only drafts it.
- Deciding from a projection. A projection may be shown, and never reaches `PlanDecision`.
- Counting per-model windows.
- A plan in the foreground. It would need a second place for its progress and would not outlive the terminal.

## Decisions

### A plan is a form of switch-at, not a new subcommand

`--from`/`--to` describes one switch and repeated `--account` describes a plan. Both share the LaunchAgent label, the lock, the log, `--status` and `--cancel`, so "only one can be registered" holds without a second check. The wrapper script needs no change.

### Each --at belongs to the --account before it

An account and its leave condition stay next to each other in the command the user confirms. `--at` takes a percentage or an ISO 8601 time with an offset. With a time, the account is left at that time, or earlier when the default condition is met: staying on a full account would leave the user's sessions blocked, which is what a plan exists to prevent.

### Nothing given is not the same as 99

Without `--at`, an account is left at 99%. From one hour before its 7-day reset it is left at 100%, because quota that is left at the reset is lost. The reset time comes from the reading that decides; if cswap gives none, the limit is 99%. The price is that a request can fail at 100% until the next check. A percentage that the user gave holds exactly, also in the last hour, so the two are stored, printed and passed to launchd differently.

Taking an account does not use the last hour: without a given percentage, an unused account counts as full from 99%. Once its leave time has passed it cannot be taken, because it would be left at once.

### --background needs --until

The deadline must be shown before the plan is registered. `--dry-run` computes the default, the latest 7-day reset of the accounts, and shows it. A default computed again at registration could be a week later than the one the user saw, so `--background` refuses to compute one. It also prints the plan before it registers it.

### Decision logic is a pure function

`PlanDecision.decide(plan:progress:accounts:now:)` returns stop, confirmed, wait or switch. The rules are checked in this order:

1. No unused account is left: stop.
2. The active account is one the plan tried to switch to: that switch worked.
3. The deadline has passed: stop.
4. No reading, or no active account: wait.
5. Another account than the plan's current one is active: stop, someone switched by hand.
6. A crash interrupted a switch less than 120 s ago: wait.
7. The leave condition is not met, or the usage it needs is unknown: wait.
8. Take the first unused account that is known to be below its limit. If there is none, wait.

An unreadable account is passed over for a later one that qualifies, and stays unused, like a full one.

### An attempt is stored before the switch

The progress file gets the attempt first, then `cswap switch` runs, then the result is stored. After a crash in between, rule 2 finds the switch that worked. `cswap` runs in its own process group and can outlive the watcher, so rule 6 waits as long as one switch may take before it decides again. If the attempt cannot be stored, no switch is made.

A tried account counts as the plan's own only while the attempt can still turn out to have worked. An attempt is settled when `cswap` ended by itself every time it was tried and a later reading still showed the old account; if that account is active afterwards, someone switched by hand. An attempt stays open after a crash, after a timeout, when `cswap` may still be running, and until there is a reading. A manual switch to the account of an open attempt cannot be told apart.

### The end is stored before the LaunchAgent is removed

A crash between the two starts the run again. It then finds that the plan has ended and only cleans up. Progress is kept until the next registration, so `--status` can still show it.

### Reports are files that a session start takes

The run writes one report file in the data directory before it removes itself, and `--cancel` writes one if the run had not ended by itself. The SessionStart hook renames a file before it reads it, so of several sessions that start at once only one gets it. It does so after `cswap list` has answered, because the hook can be stopped while it waits. A new registration keeps reports that nobody has seen. Reports start with `cswap switch report:`, because `cswap-connector:` starts the line that says cswap could not be read.

### Failed switches are spaced out

Frequent account switching can get accounts flagged, so a failed switch is not repeated at every read. The wait is 1, 2, 5 and then 10 minutes, for a plan and for a single switch. The first read after the wait makes the next attempt, so a long `--interval` is not shortened. A plan stores the wait with its progress. A single switch stores nothing, so after a restart its waits start over.

### The last reading of the unused accounts is stored

The report and `--status` say why an unused account could not be taken. `--status` and `--cancel` run in another process, so the watcher stores what its last reading said about each unused account whenever that changes.

## Implementation Contract

**Files in the plugin data directory**, with the LaunchAgent label as prefix:

| File | Content | Removed |
|---|---|---|
| `<label>.plan.json` | The plan and its progress | At the next registration |
| `<label>.ended.txt`, `<label>.ended-<uuid>.txt` | Reports not shown yet | When shown |

**Exit codes** are those of `switch-at`. For a plan, `--dry-run` exits 0 when it would switch now and 8 when it would wait. `--dry-run` and `--background` exit 4 when the first account is not the active one, and 2 for wrong arguments.

**Status output**: the registration, the current step, one line per account, the log path and the last log line. Further lines about the running watcher belong after the accounts.

**Acceptance:** `swift test` passes. No test runs the real `cswap switch`, or `launchctl` with a change.

## Risks / Trade-offs

- [Every unused account has a leave time that has passed] → The plan cannot switch any more, and still ends only at its deadline or by hand, because the list of endings is closed.
- [The report is taken by a session that is closed at once] → It is gone. `--status` still shows how the plan ended.
- [A plugin update while a plan is registered] → The next start uses the new binary, so the arguments and the progress file must stay readable.
