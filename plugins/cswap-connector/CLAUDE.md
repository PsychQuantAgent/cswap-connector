# cswap-connector — CLAUDE.md

## Purpose

Shows [claude-swap](https://github.com/realiti4/claude-swap) (`cswap`) account usage to Claude at session start and proposes account switches. Propose-only: the one command that changes cswap's state is `switch-at`, which carries out a single switch, or a plan of several, that the user set up in advance. Design and decisions: PsychQuantAgent/claude-hot-limit#42.

## Components

| Component | Type | Status |
|-----------|------|--------|
| `/cswap-connector:cswap-switch` | skill | done |
| SessionStart usage injection (`session-context`, `cswap list --json`) | hook | done |
| StopFailure rate-limit proposal (`stop-failure`, `cswap auto --once --dry-run --json`; one notification per session) | hook | done |
| UserPromptSubmit delivery of the proposal (`pending-hint`; never calls cswap) | hook | done |
| MCP server `cswap` with `cswap_usage`, `cswap_switch_preview` and `cswap_settings` (`cswap config list --json` plus `cswap list --json`); no tool switches accounts or changes a setting | mcp | done |
| `switch-at`: one switch to a named account at a given usage (`SwitchAt`, `SwitchDecision`, `AccountSwitcher`) | subcommand | done |
| `switch-at --background`: keeps it running outside the session as a one-shot LaunchAgent (`SwitchAgent`) | subcommand, launchd | done |
| `switch-at --account … --account …`: a plan of several switches in order (`SwitchPlan`, `PlanDecision`, `PlanProgress`, `SwitchPlanRun`) | subcommand, launchd | done |
| Limit errors in the session logs, which decide whether an account at 100% is left (`LimitErrors`, `LimitErrorSearch`); read only by a running switch or plan | subcommand | done |
| Rules, open questions and losses of a proposed plan (`PlanProposal`, `PlanOutlook`); shown by `--dry-run` | subcommand | done |
| A question about a running plan, handed over once at a session start or prompt (`PlanQuestion`) | hook | done |
| `plan-rules`: the user's own rules for plans, as local notes (`RecordedRules`) | subcommand | done |
| How a registered switch or plan ended, shown once at the next session start (`EndReports`) | hook | done |
| The notice of a switch, for running sessions (`SwitchNotice`, `SwitchNoticeHook`; `switch-notice` after tool calls, `pending-hint` before a prompt) | hook | done |
| Waking a main session that the limit of the account that was left stopped (`StoppedSession`, `WakeUp`, `SessionInbox`; `stop-failure` starts `wait-for-switch`) | hook, background process | done |
| Estimate of when the active account runs out (`UsageTracker`; `usage-update` reads the session logs in its own process) | hook, mcp, subcommand | done |
| One program per plugin version, and removal of versions that nothing uses (wrapper, `ProgramVersions`; runs in `usage-update`) | shared | done |
| `schemaVersion` guard, 5 s timeout, fail-open messages (`Reader`) | shared | done |

All entry points are subcommands of one Swift binary (`Sources/`), reached through `bin/cswap-connector-wrapper.sh`, which downloads the release binary for the plugin version into `${CLAUDE_PLUGIN_DATA}/versions/<version>`. Set `CSWAP_CONNECTOR_BIN` to a local build to bypass the download.

## Boundaries

- Never reimplement cswap's switching or ranking; call its JSON interface.
- Never switch accounts without the user's agreement. For `switch-at`, that means the user named the target account and the threshold in the conversation. For a plan, it means the user confirmed the whole plan, with its end time. The program never changes the accounts or their order; `PlanQuestion` only asks.
- `PlanDecision.decide` is a pure function of the plan, its stored progress, one reading and the time. Keep it that way, and let nothing but cswap's usage and reset times and the logged limit errors reach it: no projection decides a switch.
- 100% means that the limit was reached, not the percentage that is shown. An account is left at 100% only with at least 99% reported and a limit error whose reset is that of the same window. Both are needed: two accounts can reset at the same time, and sessions keep the old login for about 30 seconds after a switch, so errors of the first two minutes after a plan's switch are not counted either. `SwitchDecision` uses the same `PlanDecision.state`, so there is one rule for both.
- An account at 99% or more is never switched to, whatever `--at` says (`LeaveCondition.fullFrom`).
- A single switch stores nothing: the date of its LaunchAgent file tells from when on limit errors count.
- A recorded rule is never agreement to a plan. `RecordedRulesTests` checks that nothing but the command line reads them.
- `PlanOutlook` compares orders for the user, from reported usage and reset times only. It never reaches `PlanDecision`.
- An account is left at the reset stored in `PlanProgress.resets`, because after a reset cswap reports the next one.
- `--replace` stops the running plan first and restarts it if anything fails. Two watchers must never run at once.
- A plan stores an attempt before it runs `cswap switch`. That is how it tells its own switch from a manual one after a crash.
- Only `AccountSwitcher` runs `cswap switch`; `ReaderTests` scans the sources for it. No hook starts `switch-at`, and no MCP tool switches.
- A registration starts the program of the version that wrote it, until it ends. `--status`, `--cancel` and `--replace` of a newer version read its arguments and its `*.plan.json`, so both must keep working.
- `${CLAUDE_PLUGIN_DATA}/bin` belongs to 0.6.0 and older: their open sessions replace the program there, and their registrations start it. Never read, write or remove it.
- When the wrapper makes a new file in a version folder, add it to `ProgramVersions.remove`, or no old version is removed any more. Never let the clean-up run at a prompt.
- Never try `--background` out under the default label. Set `CSWAP_CONNECTOR_AGENT_LABEL` and put a fake `cswap` first on `PATH`.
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
- Fail open: missing cswap, errors, timeouts or a `schemaVersion` mismatch produce at most one line, never a blocked session. `switch-at` and `plan-rules` are not hooks: they have their own exit codes, and the wrapper exits 7 for them instead of 0.

## Development

- Plugin structure: see [official plugin-dev](https://github.com/anthropics/claude-plugins-official/tree/main/plugins/plugin-dev)
- Tests: `swift test` at the repo root (Swift Testing; includes stdio MCP tests against the built binary)
- Local test: `CSWAP_CONNECTOR_BIN=$PWD/.build/debug/cswap-connector claude --plugin-dir ./plugins/cswap-connector`
- Release: `make release-signed DEVELOPER_ID=<sha1>`, then `gh release create v<version> dist/cswap-connector dist/cswap-connector.sha256 dist/THIRD-PARTY-NOTICES.md`; the tag must match `plugin.json`
- Update after changes: `/harness-devtools:plugin-update cswap-connector`
- Health check: `/harness-devtools:plugin-health`
