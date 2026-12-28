# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

### Added

- **A plan of several switches** (#13). `switch-at --account <email> [--at <pct or time>] --account … --until <time> --background` uses two or more accounts in order. An account is left at 99%, or at 100% in the last hour before its 7-day reset, and at the latest at that reset, unless a usage or a time is given. Full accounts are skipped and used later once they have reset, a failed switch is tried again, and progress survives a restart or a crash. `--dry-run` shows the plan and `--status` its current step. One switch or one plan can be registered at a time.
- **A report when a registered switch or plan has ended** (#13). The next session start tells Claude once what was switched, when and at which usage, what was skipped, which accounts were never used and why, and why it ended. This includes `--cancel`.
- **Named rules for plans** (#16). `--rules use-what-expires-first` (default) or `use-everything-up` says when accounts without `--at` are left. `--after-reset keep|end` says what happens to an account that resets before its turn. `--dry-run` shows these accounts, what the order can lose, a better order if there is one, and what the plan does in each of ten cases.
- **A question instead of a change** (#16). When an account resets before its turn, the plan has no answer for it, and another order can save more quota, Claude asks the user once, at the next session start or prompt. The confirmed plan goes on unchanged. `--replace` puts an agreed new plan in the place of the running one in one step.
- **`plan-rules`** records, lists and removes the user's own rules for plans on this Mac (#16). They never start or change a plan.
- The `cswap-switch` skill builds a plan in conversation: the user's order, questions, a proposal, corrections, one agreement to the last version, registration and a report (#13, #16).

- **An estimate of when the active account reaches 100%** (#14), at session start, in `cswap_usage`, and in `switch-at --status` while a watcher runs. It comes from the recent pace in Claude Code's session logs on this Mac and is for display only. Times, token counts and percentages are kept in the plugin's data directory; no text and no project names.

### Changed

- `switch-at` tries a failed switch again after 1, 2, 5 and then every 10 minutes instead of at every read, because frequent account switching can get accounts flagged (#13).
- `switch-at --cancel` adds a line to the log, so `--status` shows that the last run was cancelled.
