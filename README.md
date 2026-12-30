# cswap-connector

A Claude Code plugin that connects to [claude-swap](https://github.com/realiti4/claude-swap) (`cswap`), a multi-account switcher for Claude Code subscriptions.

- **At session start**, Claude sees which account is active and how much 5-hour, weekly and per-model quota each account has left, with reset times, and an estimate of when the active account runs out.
- **Mid-session**, Claude can re-check through three read-only MCP tools: `cswap_usage`, `cswap_switch_preview`, and `cswap_settings`, which shows cswap's own auto-switch settings, such as its thresholds, and which accounts are disabled. `cswap_settings` needs a version newer than 0.7.0.
- **After a rate-limit failure**, if cswap's own auto-switch strategy would move to another account, you get one desktop notification per session, and Claude proposes that account on your next message.

- **When you ask for it**, Claude can set up one switch in advance: "when this account reaches 99%, switch to b@example.com". It can also set up a plan that uses several accounts in order. After such a switch, running sessions learn about it, and sessions that the old account's limit stopped go on.

The plugin never switches accounts unasked and never changes a cswap setting. Claude shows `cswap switch <email>` (all sessions) or `cswap run <email>` (this terminal only) and runs it only after you agree. Spending another account's quota is your decision.

### Switch at a given usage

`switch-at` waits until the active account reaches the usage you name, switches to the account you name, and ends:

```
cswap-connector switch-at --from <email> --to <email> --at <pct> [--until <time>] [--interval <seconds>] [--background | --dry-run]
cswap-connector switch-at --status | --cancel
```

- It compares `--at` with the higher of the 5-hour and 7-day windows. Per-model windows are not counted.
- `--at 100` means that the limit was really reached, not that 100% is shown. It switches after the 5-hour or weekly limit has stopped a request, so at least one request fails; the plan rules below say how this is recognised.
- An account at 99% or more is never switched to, also with a higher `--at`.
- It never moves on to a third account and never switches back. If the target's usage cannot be read, it waits until it can. If `cswap switch` fails, it tries again after 1, 2, 5 and then every 10 minutes, because frequent switching can get accounts flagged. It ends without switching if you switch by hand, if the target is full or no longer in `cswap list`, or at `--until` (by default, the 7-day reset of `--from`).
- The switch affects all Claude Code sessions on the machine.
- Claude sets it up only when you name the target account and the threshold, and uses `--background`: a LaunchAgent keeps it running after the session closes and after a restart, and it removes itself when it ends. Only one can run at a time.
- Ask Claude for its status, or to cancel it. The log is `switch-at.log` in the plugin's data directory. Cancel it before you uninstall the plugin, because uninstalling deletes the binary it runs.
- The exit code and the last line say what happened; `cswap-connector switch-at --help` lists the codes.

### Use several accounts in order

A plan is a list of two or more accounts, agreed once and run by the same background watcher. You say which accounts to use and in which order. Claude proposes rules and an end time for that order, shows what could be lost and what happens in each case, and registers the plan only after you agree to the whole of it. The conversation follows [Foresay](https://github.com/kiki830621/foresay).

```
cswap-connector switch-at [--rules <name>] --account <email> [--at <pct> | --at <time>] [--after-reset keep|end] --account <email> ... [--until <time>] [--interval <seconds>] [--replace] --background | --dry-run
```

For example, use a@example.com until it is full or resets, then b@example.com up to 95%, then c@example.com:

```
cswap-connector switch-at --account a@example.com --account b@example.com --at 95 --account c@example.com --until 2026-01-31T14:00:00+08:00 --background
```

The first account must be the active one. When is an account left?

| | Left at |
|---|---|
| `--rules use-what-expires-first` (default) | 99%, or 100% (limit really reached) in the last hour before its 7-day reset, and at the latest at that reset |
| `--rules use-everything-up` | 100% (limit really reached), and at the latest at its 7-day reset |
| `--at <pct>` after an account | exactly that usage, and at `--at 100` when the limit is really reached; it stays in use over its reset |
| `--at <time>` after an account, with a UTC offset | that time, or earlier at 99%, or 100% (limit really reached) in the last hour before its reset |

**100% means that the limit was reached, not the percentage that is shown.** The percentage is rounded, so an account that shows 100% can have quota left. It is left at 100% only when two things hold: cswap reports at least 99%, and Claude Code's session logs hold the error of a request that this account's 5-hour or weekly limit stopped, with the same reset time. So at least one request fails before the switch. The session it stops is told to go on a few minutes after the switch; see [What running sessions see after a switch](#what-running-sessions-see-after-a-switch). While an account shows 100% without such an error, `--status` says so. If the logs cannot be read, the account stays until its reset or the end time. Limits per model, such as Fable, do not count.

What happens in each case:

| Case | Result |
|---|---|
| An account meets its limit before its reset | One switch; its reset then changes nothing |
| An account shows 100%, but its limit has not stopped a request | It stays in use, at the latest until its reset, or beyond it with `--at 100` |
| An account reaches its reset below its limit | A switch under both rule sets; with `--at` it stays |
| The next account is full (at its given usage, at most 99%) | It is passed over, and can be used at a later switch once it has reset. If all are full, the plan stays on the account in use, also at its reset |
| The usage of the next account cannot be read | Another free account is taken, or the plan waits |
| cswap cannot be read, or the Mac sleeps | Decided at the next reading |
| An account resets before its turn | With `--after-reset end` it moves to the end. Otherwise it keeps its place. If you had not chosen and another order can save more quota, Claude asks you once, at the next session start or prompt |
| You switch by hand | The plan ends and never switches back |
| A switch fails | Tried again after 1, 2, 5 and then every 10 minutes, also across a restart |
| The end time passes | The plan ends without a switch |

- The plan also ends when it has switched to its last unused account, which then stays in use, or with `--cancel`. An account the plan has left is not used again.
- **The program never changes the accounts or their order.** `--replace` puts a new plan, which you have agreed to, in the place of the running one in one step. It starts from the account in use and cannot contain the others that were already used. If it cannot be registered, the running plan goes on.
- `--dry-run` shows all of this for your accounts, with the questions that are open and what the order can lose. Without `--until` it uses the latest 7-day reset of the accounts; `--background` needs `--until` written out.
- Progress is stored, so the plan goes on after a restart or a crash without repeating a switch. `--status` shows the current step and the state of every account.
- One switch or one plan can be registered at a time.

Claude can also keep your own rules for later plans, such as "leave b at 90%":

```
cswap-connector plan-rules --add <text> [--rules <name>] [--account <email>] [--at <pct or time>] [--after-reset keep|end]
cswap-connector plan-rules --list | --remove <number>
```

They are stored on this Mac in your words, with the options that carry them out. A rule without options is a note, because the program cannot carry it out. A recorded rule never starts or changes a plan; it only goes into the next proposal.

When a registered switch or plan has ended, the next Claude Code session start tells Claude once: each switch with its time and the usage read then, the skipped accounts, the accounts that were never used and why, and why it ended. This report starts with `cswap switch report:`.

### What running sessions see after a switch

After each switch that `switch-at` made, for one switch or a plan, Claude gets one or two sentences: from which account to which, why, how much of the new one was used, and that nothing needs to be done.

| Session | What happens |
|---|---|
| Working | Claude gets the text after its next tool calls. Each subagent and teammate gets it too, once |
| Idle | Claude gets the text with your next message. The session is not woken |
| Stopped by the 5-hour or weekly limit of the account that was left | 2 to 7 minutes after the switch it gets one message to continue the interrupted task. The time is random, so that many sessions do not start at once |
| Subagent or teammate stopped by that limit | It cannot be woken from outside. Its session is told that it goes on only after a message, and can send one |
| Started after the switch | Nothing: the block at the session start shows the new account |

- Only a session that a limit has stopped has a waiting process. It sleeps, and it ends when the session goes on, when the session ends, or one minute before the limit resets, because Claude Code can continue by itself then.
- After that message, Claude Code would start the task once more when the old limit resets. The plugin blocks this once and shows a line that says why. Claude Code adds that automatic continue did not run and asks for a prompt; nothing needs to be done.
- The message goes to the session's own [inbox](https://code.claude.com/docs/en/cross-session-messaging#the-sessions-inbox-socket), so it needs Claude Code 2.1.224 or later. Claude Code shows it as a message from another session; it cannot approve anything. With `crossSessionInbound` set to `refuse` or `hold` the session is not woken. If a message did not arrive, Claude is told so with your next message.
- The text is given for five hours after the switch.
- A switch that you make yourself with `cswap switch` is not noticed, because cswap offers no interface for that.
- Sessions that were open while the plugin was updated need `/reload-plugins` once.

### Estimate of when the account runs out

Below the active account, the block at session start and `cswap_usage` show a line like this:

```
estimate: 7d reaches 100% about 12-29 16:10 (12-29 13:15 to 12-30 02:40), at the current pace of this Mac
```

`switch-at --status` shows it too while a switch or a plan is registered. It says "not before its reset" when the reset comes first, "probably not before its reset" with the earliest time when only a faster pace would reach the limit before, and "not enough data yet" until the percentage of the account has changed twice while it was in use.

- **How.** The connector reads the time, model and token counts of your requests from Claude Code's session logs on this Mac, weighted by API price. A kernel regression over the last 24 hours gives the pace now. The percentages that cswap reports show how much use equals 1%.
- **It is an estimate, and the range is rough.** In a replay of 28 days on one Mac, the use of the next hour lay in the range 81% of the time. Further ahead it says less, because you may work faster or slower later.
- **It only sees this Mac.** Use from another computer or claude.ai is missing. When the percentage rises clearly more than the local use explains, the line says that the estimate is probably too late. A terminal started with `cswap run` is counted as use of the active account.
- **It never decides a switch.** `switch-at` and plans use only the percentages and reset times that cswap reports and, for 100%, the limit errors that Claude Code logged.

This repo is both the plugin and a single-plugin marketplace. Design: [PsychQuantAgent/claude-hot-limit#42](https://github.com/PsychQuantAgent/claude-hot-limit/issues/42).

## Requirements

- macOS 15. On macOS 13 and 14 the plugin installs 0.2.0, the last version for them.
- [claude-swap](https://github.com/realiti4/claude-swap) 1.x (`uv tool install claude-swap`) with at least one account added. Its JSON contract `schemaVersion: 1` is the only one supported.

## Install

```bash
claude plugin marketplace add PsychQuantAgent/cswap-connector
claude plugin install cswap-connector@cswap-connector
```

On first use the plugin downloads its signed, notarized binary from this repo's GitHub Release for the installed version and checks it against the published SHA-256.

After an update, open Claude Code sessions keep the version they started with, and new sessions use the new one. Each version has its own program, so they do not get in each other's way. A registered switch or plan stays with the version that registered it until it ends. A version that was not used for 14 days, is not registered and does not run is removed. (Versions up to 0.6.0 shared one file in `bin/` of the plugin data directory. Newer ones leave it alone, because old sessions and registrations may still use it.)

## What it does and does not touch

- The hooks and the MCP server run only `cswap list --json`, `cswap auto --once --dry-run --json` and, for `cswap_settings`, `cswap config list --json`. None of them changes cswap's state.
- For the estimate, it reads Claude Code's session logs (`~/.claude/projects`, or under `CLAUDE_CONFIG_DIR`) in a short background process that a session start, `cswap_usage` or `switch-at --status` starts. The first read covers 48 hours; later ones only what was added. It keeps times and numbers: use per minute, how far each file was read, hashes of request ids, and the percentages of the active account with its email address. It never stores, prints or sends prompts, replies, tool output, project names or paths.
- A running switch or plan reads the same logs for limit errors, only while the account in use shows at least 99% and its limit is 100%: first back to when the account was taken or the switch or plan was set up, then only what was added. It keeps the reset times that the errors name, and nothing else.
- `switch-at` also runs `cswap switch <email> --json`: once for a single switch, and once per step for a plan. No hook and no MCP tool starts it.
- After a switch, a stopped session gets one message through its own inbox socket on this Mac, from a process that its own hook started. No other session gets a message.
- Every failure (cswap missing, an error, a 5-second timeout, an unsupported version) produces at most one line and never blocks a session. `switch-at` is not a hook: it retries failed reads and reports its outcome in its exit code.
- Writes only under the plugin data directory: the downloaded binary of each version in use (`versions/`), the data for the estimate (`usage-*`, up to 8 days), the progress of a plan, a question about a running plan and a report of how a registered switch or plan ended (both deleted when shown), your recorded rules for plans (`plan-rules.json`), a short-lived proposal file per session that is deleted when delivered or after 30 minutes, the notice of the last switch with one empty file per session or agent that has seen it (`switch-notice`), and one small file per session that a limit has stopped (`stopped`), with the time and the reset and nothing of the conversation. The one exception is `switch-at --background`: besides its log and lock file there, it writes one LaunchAgent, `~/Library/LaunchAgents/com.psychquantagent.cswap-connector.switch-at.plist`, and removes it when it ends.
- Sends nothing over the network itself, apart from downloading its own binary; cswap does its usual usage queries.

## Development

```bash
swift test                                  # unit + stdio MCP tests
CSWAP_CONNECTOR_BIN=$PWD/.build/debug/cswap-connector \
  claude --plugin-dir ./plugins/cswap-connector
make release-signed DEVELOPER_ID=<sha1>     # universal build, sign, notarize, checksum
swift run -c release replay-evaluation 28   # compare ways to estimate the pace on your own logs
```

All dependencies are public, so the connector builds from source without access to anything else. The kernel regression comes from [StatSwiftNonparametricRegression](https://github.com/StatSwift/StatSwiftNonparametricRegression) (MIT), pinned by revision in `Package.swift`. Its licence notice is in `plugins/cswap-connector/THIRD-PARTY-NOTICES.md`; `make` copies it to `dist/`, and it is published with each release.

## License

To be decided.
