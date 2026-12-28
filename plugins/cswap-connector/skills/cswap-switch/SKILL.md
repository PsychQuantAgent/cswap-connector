---
name: cswap-switch
description: |
  Decide whether to switch Claude Code accounts with claude-swap (cswap) and propose the switch — never switch on your own.
  Also set up one switch in advance, when the user names the target account and the usage at which to switch.
  Use when the injected cswap usage shows the active account near a limit, before spending a lot of quota (Fable subagents, a wide Workflow),
  after a rate-limit failure, or when the user asks which account to use. Triggers: switch account, which account, quota left,
  out of usage, 5-hour limit, weekly limit, Fable limit, rate limited, cswap,
  switch when it reaches 99%, switch later.
allowed-tools:
  - Bash
  - AskUserQuestion
---

# cswap switch

cswap-connector shows Claude how much quota each cswap account has left and which account cswap itself would move to. This skill says how to use that information. One rule never bends: **Claude proposes a switch; the user decides; Claude runs the command only after the user agrees in the conversation.** Moving to another account spends that account's quota, and that is the user's call.

The user can also agree in advance: "when this account reaches 99%, switch to b@example.com". `switch-at` carries out that one switch; see "Switch later, at a usage the user names".

## Where the numbers come from

| Source | When | What it shows |
|---|---|---|
| The `cswap accounts` block in context | Every session start, `/clear`, compaction, resume, fork | Each account: active marker `*`, plan, `5h` / `7d` / per-model windows with reset times. `(as of N min ago)` marks a stale reading. |
| MCP tool `cswap_usage` | Any time mid-session | The same block, plus the accounts as JSON |
| MCP tool `cswap_switch_preview` | Any time mid-session | `switch` with cswap's proposed account, `no-switch`, or `blocked` (every account exhausted) |
| A `cswap proposes switching to account …` note before a prompt | After a rate-limit failure in this session | cswap's proposal, recorded when the failure happened |

A line starting with `cswap-connector:` means cswap could not be read: it is not installed, it returned an error or timed out, or its version is unsupported. Say so in one sentence and carry on; do not retry in a loop.

## When to look before acting

Check the block, or call `cswap_usage` if the block is old, before:

- dispatching Fable subagents, or anything else on a model whose per-model window (for example `Fable 100%`) is at or near its limit;
- launching a wide Workflow or several parallel agents;
- starting long work when the active account's `5h` or `7d` window is above roughly 90%.

If the active account will not last, tell the user which window is the problem and when it resets, then call `cswap_switch_preview`.

## How to propose

Use cswap's own choice, from `cswap_switch_preview` or from the rate-limit note. Do not rank accounts yourself. Show both commands and let the user choose:

- `cswap switch <email>`: switches the login for **all** Claude Code sessions on this machine.
- `cswap run <email>`: runs one Claude Code process as that account, **in this terminal only**.

Then ask, for example with AskUserQuestion: switch for all sessions, this terminal only, or stay. Run the chosen command only after the user agrees. Never run `cswap switch` or `cswap run` because a preview, a note or a high percentage suggested it.

If the preview says `no-switch`, a rate limit was probably short-burst throttling rather than exhausted quota: wait and retry instead of proposing a switch. If it says `blocked`, every account is exhausted; report the earliest reset time.

## Switch later, at a usage the user names

`switch-at` waits until the active account reaches a given usage, runs `cswap switch`, and ends once the switch has succeeded. When the switch fails, or the target's usage cannot be read, it tries again at the next read.

**Run it only when the user, in this conversation, names both the target account and the threshold.** If one is missing, ask for it. A preview, a `cswap proposes switching` note or a high percentage is never a reason to run it, and neither is an agreement from another session.

Check the setup first with `--dry-run`, then run the same command with `--background` instead:

```bash
CLAUDE_PLUGIN_DATA="${CLAUDE_PLUGIN_DATA}" "${CLAUDE_PLUGIN_ROOT}/bin/cswap-connector-wrapper.sh" switch-at --from <active email> --to <target email> --at <pct> --dry-run
```

Claude Code fills in the two paths when it loads this skill; they are not set in the Bash tool's environment. The first run may download the plugin's binary, so give it a timeout of 3 minutes. The dry run exits 8 while the threshold is not reached yet, which is the normal answer.

| Option | Meaning |
|---|---|
| `--from` | The active account, from `cswap_usage`. If another account becomes active, `switch-at` stops. |
| `--to`, `--at` | What the user named. `--at` is 40 to 99.9 and is compared with the higher of the 5-hour and 7-day windows. Per-model windows such as Fable are not counted. |
| `--until` | Optional end time, ISO 8601 with an offset. The default is the 7-day reset of `--from`. |
| `--interval` | Optional seconds between reads, 60 by default. |
| `--background` | Hands the watching to macOS (a LaunchAgent) and returns. |
| `--status` | Shows the one that is registered, or how the last one ended. Takes no other options. |
| `--cancel` | Stops and removes it. Takes no other options. |

If the command exits 0 and prints a line starting with `ended at once:`, the source was already at the threshold and `switch-at` finished while it was being set up. Report the rest of that line as the result, and do not register it again.

It is set up only if the command exits 0 and prints a line starting with `registered:`. Then tell the user:

- which accounts, threshold and end time are set;
- the switch affects **all** Claude Code sessions on this machine;
- it keeps running after this session closes and after a restart of the Mac, and removes itself when it ends;
- macOS may show a notice about a new background item;
- they can ask you at any time for its status or to cancel it.

Only one can be registered. If the command says that one already is, show it to the user and ask before cancelling it.

It reports nothing by itself. When the user asks how it went, run `--status` and report its last line. The account was switched only if that line contains `switched:` without `not` before it.

| Exit code | Meaning |
|---|---|
| 0 | `registered:` or `ended at once:`; or for `--status` and `--cancel`, done |
| 2 | Wrong arguments; the message says which |
| 3 | Not set up: the source and the target are both already at the threshold |
| 4 | Not set up: `--from` is not the active account |
| 7 | cswap could not be read, or the plugin's binary is not installed |
| 9 | It could not be registered, or its removal could not be confirmed; the message says why |

When it has ended, do not start it again and do not pick another account. A new switch needs a new request from the user.

## After a switch

On macOS, Claude Code caches the Keychain login for about 30 seconds, so a running session picks up the new account within about half a minute; restarting Claude Code applies it at once. `cswap switch N` for the account that is already active does nothing, which is expected.
