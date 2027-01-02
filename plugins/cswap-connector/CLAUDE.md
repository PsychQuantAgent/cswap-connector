# cswap-connector — CLAUDE.md

## Purpose

Shows [claude-swap](https://github.com/realiti4/claude-swap) (`cswap`) account usage to Claude at session start and proposes account switches. It keeps the user's switch queue and switches only after the user agreed: a queue that switches by itself at the limits they agreed to, `queue switch` to an account they named, or `switch-at`, a single switch set up in advance. Design and decisions: PsychQuantAgent/claude-hot-limit#42.

## Components

| Component | Type | Status |
|-----------|------|--------|
| `/cswap-connector:cswap-switch` | skill | done |
| SessionStart usage injection (`session-context`, `cswap list --json`) | hook | done |
| StopFailure rate-limit proposal (`stop-failure`, `cswap auto --once --dry-run --json`; one notification per session) | hook | done |
| UserPromptSubmit delivery of the proposal (`pending-hint`; never calls cswap) | hook | done |
| MCP server `cswap`: `cswap_usage`, `cswap_switch_preview`, `cswap_settings` (`cswap config list --json` plus `cswap list --json`), `cswap_queue`, `cswap_queue_change` (`Tools`, `Settings`, `QueueTools`; no tool switches accounts or changes a setting of cswap) | mcp | done |
| The queue: model and file (`Queue`, `QueueStore`), what a reading changes (`QueueLook`), reasons to remind or to leave (`QueueReasons`, `LeaveRule`), every text (`QueueText`) | shared | done |
| Which account is meant, how it is shown, and what a typed name means (`AccountID`, `AccountNames`) | shared | done |
| `queue`: show and change it (`QueueCommand`, `QueueChange`), and switch to an account that the user named (`QueueSwitch`) | subcommand | done |
| Reminders and notices at a break (`queue-ask`, `QueueAskHook`, `Stop`), and what Claude is told about it (`QueueHints`; next prompt, session start, rate limit) | hook | done |
| Looks of the queue (`queue-step`, `QueueAgent`): launchd starts one, and it ends by itself | subcommand, launchd | done |
| `switch-at`: one switch to a named account at a given usage (`SwitchAt`, `SwitchDecision`, `AccountSwitcher`) | subcommand | done |
| `switch-at --background`: a queue of two accounts that goes round once and reminds of nothing (`SwitchAtQueue`) | subcommand, launchd | done |
| What 0.7.0 and older registered, reached through its own program (`OldRegistration`) | subcommand | done |
| Limit errors in the session logs, which decide whether an account at 100% is left (`LimitErrors`, `LimitErrorSearch`); read only by `switch-at` and the queue | subcommand | done |
| `plan-rules`: the user's own rules for the queue, as local notes (`RecordedRules`) | subcommand | done |
| How a switch in advance or a queue ended, shown once at the next session start (`EndReports`) | hook | done |
| The notice of a switch, for running sessions (`SwitchNotice`, `SwitchNoticeHook`; `switch-notice` after tool calls, `pending-hint` before a prompt) | hook | done |
| Waking a main session that the limit of the account that was left stopped (`StoppedSession`, `WakeUp`, `SessionInbox`; `stop-failure` starts `wait-for-switch`) | hook, background process | done |
| Estimate of when the active account runs out (`UsageTracker`; `usage-update` reads the session logs in its own process) | hook, mcp, subcommand | done |
| One program per plugin version, and removal of versions that nothing uses (wrapper, `ProgramVersions`; runs in `usage-update`) | shared | done |
| `schemaVersion` guard, 5 s timeout (30 s in the background), fail-open messages (`Reader`) | shared | done |

All entry points are subcommands of one Swift binary (`Sources/`), reached through `bin/cswap-connector-wrapper.sh`, which downloads the release binary for the plugin version into `${CLAUDE_PLUGIN_DATA}/versions/<version>`. Set `CSWAP_CONNECTOR_BIN` to a local build to bypass the download.

## Boundaries

- Never reimplement cswap's switching or ranking; call its JSON interface.
- Never switch accounts without the user's agreement: a switch queue whose order and limits they agreed to, an account that they named, or a target and threshold that the user named for `switch-at`. A recorded rule is none of these. `RecordedRulesTests` checks that nothing but the command line reads them.
- The program never changes the accounts of the queue. It changes their order only when a week resets at the expected time (the account goes to the end). Any other new order is a proposal.
- Words: a *switch queue* switches by itself at the *limit*, and a *reminder* is a tag on an account that only tells. Without the tag nothing is said about percentages or expiring quota. Do not bring back a mode that asks before a switch, or a fixed percentage at which something is said. What needs the user is told all the same: a login, a pause, a weekly limit below 100% without another account, a switch that keeps failing, a new order.
- `queue.json` still has `askAt` and `goOnWithoutAnswer`, because open sessions of 0.10 and older cannot read it without them. `Queue.switchingByItself` pauses a queue that was stored to wait for answers; reading is the one place for that.
- Two accounts can have one email address. Compare, store and look up accounts by `AccountID` (email address and organization), with `isSame`, `matching` or `one`, never by `email` or number. A missing organization (older cswap, older file) fits any; an empty one is the personal account. `SameEmailTests` covers this.
- Show an account with `AccountNames.name`, never its organization, and put `shellWord` around a name in a command. Look up what the user or Claude typed once, with `AccountNames.find`, and keep the `AccountID`: a name that is looked up again can mean another account. `find(shown:)` refuses a number whose account has changed since the queue was shown.
- `Queue` and its extensions are pure functions of the stored queue, one reading and the time. Keep them that way, and let nothing but cswap's usage and reset times and the logged limit errors reach them: no projection decides a reminder or a switch.
- Every way to change the queue goes through `QueueSwitch`, under one lock, and is stored before it is shown. The command and the MCP tool share that code. An MCP tool that switches must not exist.
- A list of accounts that was read without the lock can be older than the queue. Take `QueueSwitch.updater()` before the read; it drops the list when the queue has changed. Before a switch, read with the lock.
- `QueueRandomTests` checks the rules above with random sequences. Give it a new step when the queue learns something new, and run it with `CSWAP_RANDOM_SEQUENCES=2000` after a change to `QueueLook`, `QueueReasons` or `QueueSwitch`.
- A prompt does not say who wrote it. `PromptOrigin` is the one place that recognises messages of other sessions, agents and this plugin by their first words; check them when Claude Code changes. A text that asks for the user's answer, also the proposal after a rate limit, waits for a prompt that is not one of these. Other prompts can have come in between, so such a text says when the notice was shown, and not that it was the last answer.
- A text that tells Claude how to carry out an agreement comes from `QueueText.howTo`: it names the tool with the dialog, and the command only for a client without one. While the queue is paused, a new order needs no dialog and starts no switch, so the texts about it promise neither.
- A line for the user is claimed in the file before it is shown, so that one of several sessions shows it. Keep that order: a reminder that nobody sees is better than eight.
- The `Stop` hook shows a line only when its input has `background_tasks` and `session_crons`, both empty. It answers with `systemMessage` alone, because anything else makes Claude go on.
- `queue-ask` runs after every answer of every session. The lines at the top of the wrapper decide with files and builtins of the shell. The date of `next-look` is the time of the next look; `QueueStore` removes the file when no look is needed. For a queue with limits it is `next-look-2`, because a program without limits would remove the other one. Measure after a change.
- `queue.json` is in the Claude config folder and not in the plugin's data, because the user looks at it. A file that cannot be read or that a newer version wrote is never overwritten.
- 100% means that the limit was reached, not the percentage that is shown. An account is left at 100% only with at least 99% reported and a limit error whose reset is that of the same window. Both are needed: two accounts can reset at the same time, and sessions keep the old login for about 30 seconds after a switch, so errors of the first two minutes after a switch are not counted either. The clock can be set back: a time from before that lies in the future must not keep errors away (`Queue.followClock`). `LeaveRule` is the one place for this; `SwitchDecision` and the queue use it.
- An account is never switched to when it is full (99%). One at the percentage at which it would be left again is not offered, and `queue switch` refuses it; `LeaveRule.takesBelow` is the one place for this. `Queue.remindsAt` is the one place for the percentages at which the user is reminded.
- Every switch has a line in the history before `cswap switch` runs, and that line says what is known: `confirmed` (cswap reported it, or the target was seen in use), without `confirmed` nobody knows, and a switch that failed for certain has no line. `AccountSwitcher.attempt` keeps it true, for the queue and for `switch-at` in a terminal, and stores cswap's answer before it reads the list. `SwitchRecord.explains` is the one place that decides whether a change of the account comes from a switch: at any age when it is confirmed, for ten minutes from its start when nobody knows. After that `SwitchRecord.canBeReason` decides whether the pause says that nobody has seen the result: yes, unless a look later than these ten minutes still saw the account from before (`seenAt`), or a look since then saw another account (`changedAt`). For a switch of `switch-at` beside a queue, or one of an earlier queue, `Queue.explanation` asks them too, and looks first whether the switch is between these two accounts and was not taken back. Do not add a second rule or a second place for the result.
- `switch-at` in a terminal decides again from a list that it read with the lock.
- `cswap switch` gets the number from the list that was just read, because cswap refuses an email address of two accounts and a number can change. The check afterwards compares the identity.
- `history.jsonl` also counts for the limits on frequent switches (`QueueStore.recentSwitches`), because it outlasts `queue stop`. One attempt gives one line (`SwitchRecord.isSame`), and a line is removed only when its switch has certainly failed. `QueueStore.unknownAttempts` counts the lines without a result: `switch-at` ends after three within an hour. A switch counts from its start until its result is known.
- Only `AccountSwitcher` runs `cswap switch`; `ReaderTests` scans the sources for it, and only `SwitchAt` and `QueueSwitch` may use it.
- The LaunchAgent of the queue names the program of one version. `usage-update` moves it to the running version, so a look must work with a queue that another version stored; `Queue.currentFormat` guards this. launchd has one job per user, and not per Claude config folder: `QueueAgent` leaves a job alone that is not of its own folder.
- A registration of 0.7.0 or older starts its own program until it ends. Only that program knows its files, so `--status` and `--cancel` go through it, and only if it lies in the plugin's data. launchd can still have the job when its file is gone, so `OldRegistration` asks launchd too, and says that nothing is registered only when launchd says so.
- `${CLAUDE_PLUGIN_DATA}/bin` belongs to 0.6.0 and older: their open sessions replace the program there, and their registrations start it. Never read, write or remove it.
- When the wrapper makes a new file in a version folder, add it to `ProgramVersions.remove`, or no old version is removed any more. Never let the clean-up run at a prompt.
- A change through the MCP server after which the queue can switch by itself needs the user's yes in a dialog, unless it could do so before and can do no more now (`QueueText.agreement`, `MCPServer.changeQueue`). So `resume`, another account, another order, any change of the limit of an account and a lower default limit ask; removing an account and a higher default limit do not. Since protocol revision 2026-07-28 the client repeats the call with the answer; an older client gets a request during the call. `QueueConsentTests` covers both. Do not hold the lock while the dialog is open.
- Never try `--background` or `queue set` out under the default label. Set `CSWAP_CONNECTOR_AGENT_LABEL` and put a fake `cswap` first on `PATH`.
- Failed switches are spaced out by `RetryWait` (1, 2, 5, then every 10 minutes), because frequent switching can get accounts flagged. Never retry a switch at every read. For the same reason, tests and manual checks never run a real switch; see the root `CLAUDE.md`.
- The estimate is for display. `UsageEstimateTests` checks that no deciding file names it.
- `SessionLogReader` is the only code that sees session logs. For the estimate it passes on a time, a hash and a number. For a limit error it passes the text to `LimitErrors`, which keeps only the reset time it names. Never store or print anything else from them, also not in an error message.
- `pending-hint` runs at every prompt: it reads a few small files and starts nothing.
- `switch-notice` runs after the tool calls of every session and agent. The first lines of the wrapper decide with file tests and builtins of the shell. Put nothing before them, start no program there, and measure after a change.
- Hook input, prompt text and the token of the inbox never go into the arguments or the environment of a process that we start, nor into a file or log. Hand them over as input.
- A waiting process posts only to the inbox of the session whose hook started it (`CLAUDE_CODE_MESSAGING_SOCKET`), and only after the limit of the account that was left stopped it. Never message another session, and never type into a terminal.
- The form of an inbox message is not documented. It is the one in Claude Code's own debug log. `SessionInbox` is the only place that knows it. The process must end right after sending: on macOS the token counts only for a process that is gone. Without that, a session that bypasses permission prompts holds the message.
- A message in the inbox does not end Claude Code's own wait for the reset. `SwitchNoticeHook.secondStart` blocks that start once, by the first sentence of its prompt. Check both texts, and the wait, when Claude Code changes.
- To test a stop by the limit, use a fake API server and a fake login in a `CLAUDE_CONFIG_DIR` of its own: a 429 with the `anthropic-ratelimit-unified-*` headers gives the real error text, hook input and wait. Never use up a real limit.
- Before you change the method, bins or bandwidths of `UsagePace`, run `replay-evaluation`. Publish only relative errors, never your own totals or dates.
- Kernel regression and GCV come from `StatSwiftNonparametricRegression`. Do not copy them here. When its revision changes, check `THIRD-PARTY-NOTICES.md`.
- No dependency from claude-hot-limit on this plugin (limiter integration is claude-hot-limit#43).
- Fail open: missing cswap, errors, timeouts or a `schemaVersion` mismatch produce at most one line, never a blocked session. `queue`, `switch-at` and `plan-rules` are not hooks: they have their own exit codes, and the wrapper exits 7 for them instead of 0.

## Development

- Plugin structure: see [official plugin-dev](https://github.com/anthropics/claude-plugins-official/tree/main/plugins/plugin-dev)
- Tests: `swift test` at the repo root (Swift Testing; includes stdio MCP tests against the built binary)
- Local test: `CSWAP_CONNECTOR_BIN=$PWD/.build/debug/cswap-connector claude --plugin-dir ./plugins/cswap-connector`
- Release: `make release-signed DEVELOPER_ID=<sha1>`, then `gh release create v<version> dist/cswap-connector dist/cswap-connector.sha256 dist/THIRD-PARTY-NOTICES.md`; the tag must match `plugin.json`
- Update after changes: `/harness-devtools:plugin-update cswap-connector`
- Health check: `/harness-devtools:plugin-health`
