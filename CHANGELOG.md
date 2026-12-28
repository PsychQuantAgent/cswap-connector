# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

### Added

- **A plan of several switches** (#13). `switch-at --account <email> [--at <pct or time>] --account … --until <time> --background` uses two or more accounts in order. An account is left at 99%, or at 100% in the last hour before its 7-day reset, unless a usage or a time is given. Full accounts are skipped and used later once they have reset, a failed switch is tried again, and progress survives a restart or a crash. `--dry-run` shows the plan and `--status` its current step. One switch or one plan can be registered at a time.
- **A report when a registered switch or plan has ended** (#13). The next session start tells Claude once what was switched, when and at which usage, what was skipped, which accounts were never used and why, and why it ended. This includes `--cancel`.
- The `cswap-switch` skill drafts a plan, soonest weekly reset first, and registers it after one confirmation.

- **An estimate of when the active account reaches 100%** (#14), at session start, in `cswap_usage`, and in `switch-at --status` while a watcher runs. It comes from the recent pace in Claude Code's session logs on this Mac and is for display only. Times, token counts and percentages are kept in the plugin's data directory; no text and no project names.

### Changed

- `switch-at` tries a failed switch again after 1, 2, 5 and then every 10 minutes instead of at every read, because frequent account switching can get accounts flagged (#13).
- `switch-at --cancel` adds a line to the log, so `--status` shows that the last run was cancelled.
