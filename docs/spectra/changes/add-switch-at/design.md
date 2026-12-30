## Context

`add-cswap-usage-connector` lists "switching accounts automatically, or exposing any tool or hook that switches" as a non-goal, because spending another account's quota is the user's decision. That reason still holds. `switch-at` carries out one switch the user already decided, with both accounts and the threshold named by the user.

Facts about cswap 1.x this design uses (read in its source, 2026-12-28):

- `usageStatus` is `ok` only while the measurement is recent enough to act on, normally at most 5 minutes old. Older data appears as `lastGoodUsage` with another status.
- `cswap switch <email> --json` never prompts, prints one JSON object, and skips the account list that the plain form prints afterwards. It can wait for several locks of about 10 s each, for Keychain calls of 5 s each and for a token refresh of about 10 s.
- `cswap config` accepts auto-switch thresholds from 40 to 99.9.

## Goals / Non-Goals

**Goals:**

- One switch, to the account the user named, at the usage the user named.
- Every way it can end is distinguishable from its exit code and its last line.

**Non-Goals:**

- An MCP tool or a hook that switches or that starts `switch-at`.
- Choosing the target, moving on to a third account, or switching back.
- Counting per-model (`scoped`) windows. The threshold is about the account, not about one model.
- A permanent service. The LaunchAgent exists only while one agreed switch is pending.
- A notification when it ends. `osascript` notifications are shown as coming from Script Editor, and macOS drops them without an error when that app may not notify, so they would not be reliable.

## Decisions

### Decision logic is a pure function

`SwitchDecision.decide(accounts:from:to:at:until:now:)` returns wait, switch or stop with a reason. The loop around it gets its clock, sleep and command runner injected, so tests never sleep and never run cswap.

### Only AccountSwitcher runs cswap switch

`Reader` keeps its two read-only invocations. The source-scanning test allows a `switch` argument list in `AccountSwitcher.swift` and nowhere else, and checks that only `SwitchAt.swift` and `main.swift` use the type.

### A stale reading keeps the loop waiting

A reading counts only when `usageStatus` is `ok` and no counted window has passed its reset time. cswap can serve a measurement that is a few minutes old, so a high percentage from before a reset would otherwise cause a needless switch.

### An unknown target is waited for

When the source has reached the threshold but the target's usage cannot be trusted, `switch-at` logs that once and keeps reading. One failed usage request must not end a run that the user expects to last until it succeeds. It ends without switching only when the target is known to be full or is no longer in the list.

### The switch gets 120 seconds

The reader's 5 s limit would end a slow switch halfway through writing credentials. 120 s is above the sum of cswap's own waits. The outcome is decided by reading the list again, not by the switch command's exit code.

### A failed switch is tried again at the next read

"One switch" means one successful switch. A failed attempt is logged, and the next read decides again with the same checks. If that read shows the target as active, the earlier attempt worked after all and `switch-at` ends as switched. When every attempt fails until `--until`, it exits 6.

### A LaunchAgent keeps it running

`--background` writes a LaunchAgent and starts it. The file is the registration: launchd starts the run again at login while the file exists, and the run deletes the file when it ends for any reason other than a crash. After a crash launchd starts it again (`KeepAlive` with `SuccessfulExit` false), so a registered run always ends with exit code 0; its outcome is the last line of the log.

- `--until` is written as an absolute time, so a later start does not compute a new default.
- The program is the binary that registered it. The wrapper keeps it in `${CLAUDE_PLUGIN_DATA}/bin`, which survives plugin updates; the versioned plugin cache folder does not. An update replaces that file by renaming, so a running process is not affected and the next start uses the new version.
- `PATH` starts with the folder where `cswap` was found at registration. The variables that decide which accounts cswap sees are passed on.
- A resumed run does not give up on a failed first read, because at login cswap may not be readable yet.
- `--background` and `--cancel` hold a file lock in the data directory, one per label, so that two sessions cannot remove each other's job. The run itself deletes its file without the lock and then waits at most 5 s for it, because `--background` may hold the lock while it waits for that run.
- `launchctl print` exits with 113 when the job does not exist. Any other failure, or no answer, means that the state is unknown, and `--cancel` then never reports success.
- Stopping it does not cut a switch halfway: Foundation starts `cswap` in a process group of its own, which launchd leaves alone.

### The first read validates the arguments

Unknown accounts and the default `--until` need the account list, so mistakes are reported at once instead of hours later. A failed first read is tried 3 times, 5 s apart. Later failed reads are retried until `--until`.

### Dry run makes one decision and exits

`--dry-run` reads once, prints what `switch-at` would do now, and exits. Claude can check the setup without leaving a second watcher running.

### Exit codes are separate from the hooks

Every other subcommand still exits 0, because hooks must never block a session. `switch-at` is not a hook. The wrapper script follows the same split: for `switch-at` it prints its failure to stderr and exits 7.

## Implementation Contract

**Exit codes and last lines:**

| Code | Last line starts with | Meaning |
|---|---|---|
| 0 | `switched:`, `would switch:`, `registered:` or `ended at once:` | The target is active; with `--dry-run`, it would switch now; with `--background`, it is registered, or it already ended and the line says how |
| 2 | `cswap-connector:` | Wrong arguments; nothing was watched |
| 3 | `not switched:` | The target is at or above the threshold, or no longer in `cswap list` |
| 4 | `not switched:` | The active account is no longer `--from` |
| 5 | `not switched:` | `--until` passed |
| 6 | `switch failed:` | Every attempt failed until `--until` passed |
| 7 | `cswap-connector:` | cswap could not be read at the start, or the binary could not be installed |
| 8 | `would keep waiting:` | `--dry-run` only |
| 9 | `cswap-connector:` | The LaunchAgent could not be registered, or its removal could not be confirmed |

Lines on stdout start with a local time and offset, before the text in the table. The lines of `--background`, `--status` and `--cancel` have no time. Codes 2, 7 and 9 print to stderr, without a time. Output is unbuffered.

**Acceptance:** `swift test` passes, including tests that run the built binary with a fake cswap. No test runs the real `cswap switch` or `launchctl` with a change.

## Risks / Trade-offs

- [The user forgets a registered switch] → It ends at `--until` at the latest, and `--status` shows it.
- [The plugin is uninstalled while one is registered] → The binary is gone and launchd cannot start it; the README says to cancel first.
- [Usage jumps past the threshold between two polls] → The switch happens at the next poll; the user picks a lower threshold for more margin.
- [An older binary without `switch-at` prints its usage and exits 0] → The wrapper installs the version that matches the plugin, and the skill requires the `switched:` line as well as exit code 0.
