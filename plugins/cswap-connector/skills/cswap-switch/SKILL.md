---
name: cswap-switch
description: |
  Decide whether to switch Claude Code accounts with claude-swap (cswap) and propose the switch — never switch on your own.
  Also set up one switch in advance, when the user names the target account and the usage at which to switch,
  or a plan that uses up several accounts in order, when the user confirms the order.
  Use when the injected cswap usage shows the active account near a limit, before spending a lot of quota (Fable subagents, a wide Workflow),
  after a rate-limit failure, or when the user asks which account to use. Triggers: switch account, which account, quota left,
  out of usage, 5-hour limit, weekly limit, Fable limit, rate limited, cswap,
  switch when it reaches 99%, switch later, switch plan, use up all accounts, use the accounts in order,
  the switch plan ended.
allowed-tools:
  - Bash
  - AskUserQuestion
---

# cswap switch

cswap-connector shows Claude how much quota each cswap account has left and which account cswap itself would move to. This skill says how to use that information. One rule never bends: **Claude proposes a switch; the user decides; Claude runs the command only after the user agrees in the conversation.** Moving to another account spends that account's quota, and that is the user's call.

The user can also agree in advance: "when this account reaches 99%, switch to b@example.com". `switch-at` carries out that one switch; see "Switch later, at a usage the user names". For several accounts in a row it carries out a plan the user confirmed once; see "Use up several accounts in order".

## Where the numbers come from

| Source | When | What it shows |
|---|---|---|
| The `cswap accounts` block in context | Every session start, `/clear`, compaction, resume, fork | Each account: active marker `*`, plan, `5h` / `7d` / per-model windows with reset times. `(as of N min ago)` marks a stale reading. |
| MCP tool `cswap_usage` | Any time mid-session | The same block, plus the accounts as JSON |
| MCP tool `cswap_switch_preview` | Any time mid-session | `switch` with cswap's proposed account, `no-switch`, or `blocked` (every account exhausted) |
| A `cswap proposes switching to account …` note before a prompt | After a rate-limit failure in this session | cswap's proposal, recorded when the failure happened |
| A report below the accounts block that starts with `cswap switch report:` | Once, at the first session start after a registered switch or plan ended | What was switched and when, with the usage read then, what was skipped, which accounts were never used and why, and why it ended. Tell the user in your next reply. |

The line `estimate:` below the active account says when it reaches 100% at the current pace of this Mac. Use it to say what may happen, call it an estimate, and pass on the range as rough: use changes, and about one time in five even the next hour falls outside it. It never replaces the percentages: do not propose, set up or run a switch because of it alone.

A line starting with `cswap-connector:` means there is no account usage: cswap is not installed, returned an error or timed out, its version is unsupported, or the plugin's own binary is not installed yet. A line starting with `cswap switch report:` is something else: it says how a registered switch or plan ended. Say so in one sentence and carry on; do not retry in a loop.

## When to look before acting

Check the block, or call `cswap_usage` if the block is old, before:

- dispatching Fable subagents, or anything else on a model whose per-model window (for example `Fable 100%`) is at or near its limit;
- launching a wide Workflow or several parallel agents;
- starting long work when the active account's `5h` or `7d` window is above roughly 90%.

If the active account will not last, tell the user which window is the problem and when it resets, then call `cswap_switch_preview`.

## How to propose

Use cswap's own choice, from `cswap_switch_preview` or from the rate-limit note. For a single switch, do not rank accounts yourself. Show both commands and let the user choose:

- `cswap switch <email>`: switches the login for **all** Claude Code sessions on this machine.
- `cswap run <email>`: runs one Claude Code process as that account, **in this terminal only**.

Then ask, for example with AskUserQuestion: switch for all sessions, this terminal only, or stay. Run the chosen command only after the user agrees. Never run `cswap switch` or `cswap run` because a preview, a note or a high percentage suggested it.

Do not switch back and forth, and do not run a switch just to try it out: frequent switching can get accounts flagged.

If the preview says `no-switch`, a rate limit was probably short-burst throttling rather than exhausted quota: wait and retry instead of proposing a switch. If it says `blocked`, every account is exhausted; report the earliest reset time.

## Switch later, at a usage the user names

`switch-at` waits until the active account reaches a given usage, runs `cswap switch`, and ends once the switch has succeeded. When the target's usage cannot be read, it waits until it can. When the switch fails, it tries again after 1, 2, 5 and then every 10 minutes.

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

Only one can be registered, a switch or a plan. If the command says that one already is, show it to the user and ask before cancelling it.

When it has ended, the next session start shows a report once. When the user asks earlier, run `--status` and report its last line. The account was switched only if that line contains `switched:` without `not` before it.

| Exit code | Meaning |
|---|---|
| 0 | `registered:` or `ended at once:`; or for `--status` and `--cancel`, done; with `--dry-run`, it would switch now |
| 2 | Wrong arguments; the message says which |
| 3 | Not set up: the source and the target are both already at the threshold |
| 4 | Not set up: `--from`, or the first account of a plan, is not the active account |
| 7 | cswap could not be read, or the plugin's binary is not installed |
| 8 | With `--dry-run`: it would keep waiting |
| 9 | It could not be registered, or its removal could not be confirmed; the message says why |

When it has ended, do not start it again and do not pick another account. A new switch needs a new request from the user.

## Use up several accounts in order

When the user wants to use several accounts one after another, for example to use up what is left before the weekly resets, `switch-at` can run a plan: two or more accounts in order, confirmed once.

**1. Draft.** Call `cswap_usage`. Put the active account first, because a plan must start there. Order the others by weekly reset, soonest first. Give an account a leave condition only when the user named one: a usage or a time. Otherwise leave out `--at`; the default is 99%, and 100% in the last hour before the account's weekly reset. This is the only case in which you order accounts yourself, and the order is a draft.

**2. Dry run.** It checks the draft, prints the end time of the plan and says what would happen now:

```bash
CLAUDE_PLUGIN_DATA="${CLAUDE_PLUGIN_DATA}" "${CLAUDE_PLUGIN_ROOT}/bin/cswap-connector-wrapper.sh" switch-at \
  --account a@example.com --account b@example.com --at 95 --account c@example.com --at 2026-01-31T14:00:00+08:00 --dry-run
```

`--at` belongs to the `--account` before it. A usage holds exactly, also in the last hour. So `--at 99` is not the same as no `--at`. With a time, the account is left at that time, or earlier when the default condition is met. Without `--until`, the plan ends at the latest 7-day reset of its accounts.

**3. Show it and ask once.** Show a table with the account, its usage now, its weekly reset time and its leave condition, in order. Below it, state the end time and what the plan does not cover:

- it switches the login of **every** Claude Code session on this Mac;
- in the last hour before a weekly reset, an account without a given usage is used up to 100%, so a request can fail until the next check has switched the account;
- per-model limits such as Fable are not counted, so a model can run out while the plan stays on the account.

Let the user edit it, and ask for one confirmation. An edit, or any later change to the accounts, order, conditions or end time, needs a new table and a new confirmation. Being asked to draft a plan is not a confirmation.

**4. Register.** Run the confirmed command with `--background` instead of `--dry-run`, and with `--until` set to the end time you showed; it is required here. The rest is as for one switch: it is set up only if the command exits 0 and prints a line starting with `registered:`.

What the plan then does by itself, so do not ask the user again:

- It leaves the active account when its condition is met and takes the first account in the list that was not used yet and is below its own limit. A full account is skipped, and taken at a later switch if it has reset by then. An account that was left is not used again.
- An account whose usage cannot be read is not taken. While no account can be taken, it waits.
- A failed switch is tried again after 1, 2, 5 and then every 10 minutes.

It ends when it has switched to its last unused account, when its end time passes, when someone switches by hand, or with `--cancel`. It never switches back. While it is registered, a `cswap switch` by hand ends it, so say that before you run one.

To change a registered plan: draft and confirm the new one, `--cancel` the old one, then register. `--status` shows the current step and, for each account, whether it was used, skipped or is still to come, and why it could not be taken at the last reading.

## After a switch

On macOS, Claude Code caches the Keychain login for about 30 seconds, so a running session picks up the new account within about half a minute; restarting Claude Code applies it at once. `cswap switch N` for the account that is already active does nothing, which is expected.
