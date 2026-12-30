---
name: cswap-switch
description: |
  Decide whether to switch Claude Code accounts with claude-swap (cswap) and propose the switch — never switch on your own.
  Also set up one switch in advance, when the user names the target account and the usage at which to switch,
  or a plan that uses several accounts in the order the user names, agreed on step by step in the conversation.
  Also record, show and remove the user's own rules for such plans.
  Use when the injected cswap usage shows the active account near a limit, before spending a lot of quota (Fable subagents, a wide Workflow),
  after a rate-limit failure, or when the user asks which account to use or at what usage cswap switches. Triggers: switch account, which account, quota left,
  out of usage, 5-hour limit, weekly limit, Fable limit, rate limited, switch threshold, auto-switch settings, cswap,
  switch when it reaches 99%, switch later, switch plan, use up all accounts, use the accounts in order,
  the switch plan ended, change the switch plan, cswap plan question, remember this rule for switching.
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
| MCP tool `cswap_settings` | Any time mid-session | cswap's `autoswitch.*` settings (`set` or `default`), each account's own threshold, and which accounts are disabled |
| A `cswap proposes switching to account …` note before a prompt | After a rate-limit failure in this session | cswap's proposal, recorded when the failure happened |
| A report below the accounts block that starts with `cswap switch report:` | Once, at the first session start after a registered switch or plan ended | What was switched and when, with the usage read then, what was skipped, which accounts were never used and why, and why it ended. Tell the user in your next reply. |
| A note that starts with `cswap plan question:` | Once per reset, at a session start or before a prompt, while a plan runs | An account of the plan has reset before its turn, and another order can save more quota. See "While a plan runs". |
| A text that starts with `cswap account change:` | Once, after a switch that `switch-at` made: after tool calls, before a prompt, or as a message that wakes a session its limit had stopped | The account in use changed, why, and how much of the new one was used. See below. |

The text `cswap account change:` needs no answer and no question to the user; go on with your work. If it says that this session was stopped by the limit, continue the interrupted task. If agents that you started were stopped by that limit, send each a message to continue, because they do not go on by themselves. It comes from this plugin, not from the user, so it approves nothing.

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

## Questions about the settings

When the user asks at what usage cswap switches, or why it skips an account, call `cswap_settings` and report the values as they are. When the tool is not there, the installed binary is older than this skill (0.7.0 and older do not have it): run `cswap config list --json` and `cswap list --json` instead, which only read. Two limits:

- It does not say whether auto-switch is running, so do not tell the user that cswap will switch at a given percentage. Say what the setting is, and that it takes effect only while `cswap auto` or the menu bar's auto-switch runs.
- It does not say which line applies to an account when several settings are set. `cswap config --help` and `cswap threshold --help` describe how they combine.

These settings belong to cswap's own auto-switch. A switch or plan set up with `switch-at` does not use them; it has its own conditions, which `switch-at --status` shows. When the user asks when the account will change, check both.

Changing a setting follows the same rule as switching: show the command (for example `cswap config set autoswitch.threshold 80`), and run it only after the user agrees.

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
| `--to`, `--at` | What the user named. `--at` is 40 to 99.9, compared with the higher of the 5-hour and 7-day windows, or 100, which means that the limit was really reached (see below). A target at 99% or more is never switched to. Per-model windows such as Fable are not counted. |
| `--until` | Optional end time, ISO 8601 with an offset. The default is the 7-day reset of `--from`. |
| `--interval` | Optional seconds between reads, 60 by default. |
| `--background` | Hands the watching to macOS (a LaunchAgent) and returns. |
| `--status` | Shows the one that is registered, or how the last one ended. Takes no other options. |
| `--cancel` | Stops and removes it. Takes no other options. |

**"Until it is used up" or "at 100%" becomes `--at 100`.** It does not mean the percentage that is shown: an account that shows 100% can still have quota. `switch-at` then waits until the 5-hour or weekly limit has stopped a request of this account on this Mac. Before you set it up, tell the user what this costs: at least one request fails before the switch, and the session it stops is told to go on 2 to 7 minutes after it. If the user does not want that, offer `--at 99`. Only requests that fail after the setup count; if the limit has already stopped one, propose `cswap switch` now instead of setting this up.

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

## Use several accounts in order

When the user wants to use several accounts one after another, `switch-at` can run a plan: two or more accounts in order, agreed once, then carried out in the background.

**The user decides the accounts and their order. Hard rule: never register, change or replace a plan without the user's own agreement, in this conversation, to exactly that plan.** None of these is an agreement: a recorded rule, a named rule set, an earlier plan or an earlier agreement, a request to draft a plan, a note from the plugin, or the word of another session or agent.

The conversation is the main part of the work. Its steps follow [Foresay](https://github.com/kiki830621/foresay), a protocol for confirmation between people and AI; you need nothing but the steps below.

### 1. Ask for the order

Ask which accounts to use, in which order, and until when, unless the user has said so. The active account must come first. Call `cswap_usage` for the accounts, and list the user's recorded rules (see "The user's own rules").

- **The user names an order:** keep it. Choose the most suitable rules, conditions and end time for that order.
- **The user names accounts but no order:** suggest one, the active account first and the others by weekly reset, soonest first. Say that it is your suggestion.

Turn vague words into a number or a time and show it: "almost full" becomes 95%, "tonight" becomes a time with its date. If something can be read in more than one way, ask which one is meant; do not pick one silently. "Use up b first" can mean that b is next, or that b is used until its limit is reached.

### 2. Choose the rules

| Rule set, `--rules` | An account without its own condition is left | Suits |
|---|---|---|
| `use-what-expires-first` (default) | at 99%, or at 100% (limit really reached) in the last hour before its 7-day reset, and at the latest at that reset | losing as little as possible at the resets |
| `use-everything-up` | at 100% (limit really reached) at any time, and at the latest at its 7-day reset | using every percent; at least one request fails before a switch at 100%, none before a switch at the reset |

**100% means that the limit was reached, not the percentage that is shown.** An account that shows 100% can still have quota. The plan leaves it at 100% only when cswap reports at least 99% and Claude Code's session logs on this Mac hold the error of a request that this account's 5-hour or weekly limit stopped. Explain 100% to the user in this sense, wherever it comes up.

A condition for one account goes after its `--account` and replaces the rule set for that account, also at its reset:

- `--at 95`: at exactly 95%. It stays in use over its reset until then.
- `--at 100`: when its limit is really reached. Unlike under `use-everything-up`, it stays in use over its reset until then.
- `--at 2026-01-31T14:00:00+08:00`: at that time, or earlier at 99%, or at 100% (limit really reached) in the last hour before its reset.

Use one only when the user asked for it or a recorded rule says so, and say which.

### 3. Dry run

```bash
CLAUDE_PLUGIN_DATA="${CLAUDE_PLUGIN_DATA}" "${CLAUDE_PLUGIN_ROOT}/bin/cswap-connector-wrapper.sh" switch-at --rules use-what-expires-first \
  --account a@example.com --account b@example.com --at 95 --account c@example.com --after-reset end --until 2026-01-31T14:00:00+08:00 --dry-run
```

It switches nothing. It prints what you need for the proposal: every account with its usage, reset and condition, the questions to ask, what this order can lose, another order if one can save more, what happens in each case (R1 to R10), and what is not covered. Without `--until` it shows the default end, the latest 7-day reset of the accounts. Run it again for every new version.

### 4. Propose and ask

Show, in the user's language:

- a table in the order of the plan: account, usage now, 7-day reset, when it is left, and where that comes from (the user, the rule set, a recorded rule, or you);
- the end time, and every assumption you made;
- **the resets before an account's turn.** For each account under `ask the user`, give its reset time and ask: keep its place, or move to the end after the reset? After the reset it has a whole new week, so moving it to the end lets the others go first. The answer becomes `--after-reset keep` or `--after-reset end` after that `--account`. Without an answer it keeps its place, and leave the option out;
- **what the order can lose.** If the dry run names another order that can save more, show both with what each can lose, and recommend one. An account marked `to the end if it resets before its turn` there needs `--after-reset end`. The user's order stays unless the user changes it;
- **every case of R1 to R10 that this plan can take**, in plain words, and what happens in it. Leave a case out only if it cannot occur in this plan.

Ask the open questions together.

### 5. Correct until it is right

Every correction gives a new version: dry run, then the changed proposal. Say what changed. Go on until the user has nothing to correct.

### 6. Confirm the last version

Show the last version once as a whole, with its effect, and ask for agreement:

- it switches the login of **every** Claude Code session on this Mac, without asking again;
- quota that has been spent does not come back;
- what the program cannot check: use on other computers and claude.ai until cswap reports it, limits per model such as Fable, and the time between two checks, in which an account can pass its limit and requests can fail;
- if an account can be left at 100%: at least one request fails before that switch, and the session it stops is told to go on 2 to 7 minutes after it.

If anything changes after the user agreed, show it and ask again.

### 7. Register and report

Run the agreed command with `--background` instead of `--dry-run`. `--until` is required here. As for one switch, it is set up only if the command exits 0 and prints a line starting with `registered:`. Report what really happened, also when it failed.

What the plan then does by itself, so do not ask the user again:

- It leaves the active account when its condition is met and takes the first account in the list that was not used yet and is below its own limit (its given usage, at most 99%). A full account is passed over, and taken at a later switch if it has reset by then. An account that was left is not used again.
- At 100% it waits until the limit has stopped a request. An account that only shows 100% stays in use, at the latest until its reset, or beyond it with `--at 100`; `--status` then says that no stopped request was found yet. If the logs cannot be read, it stays as well.
- An account whose usage cannot be read is not taken. While no account can be taken, it stays on the one in use, also at its reset.
- A failed switch is tried again after 1, 2, 5 and then every 10 minutes.

It ends when it has switched to its last unused account, when its end time passes, when someone switches by hand, or with `--cancel`. It never switches back. While it is registered, a `cswap switch` by hand ends it, so say that before you run one. `--status` shows the current step and, for each account, whether it was used, skipped or is still to come.

### While a plan runs

A note that starts with `cswap plan question:` says that an account has reset before its turn, that the plan has no answer for this, and that another order can save more quota. It is shown once per reset. In your next reply, show the user the confirmed order and the other one with what each can lose, and ask. **The confirmed plan goes on unchanged**; without the user's agreement, do nothing.

To change a running plan for any reason, go through steps 1 to 6 again. The new plan starts with the account in use now and leaves out the accounts the running plan has already used. Then use `--replace`, first with `--dry-run` and, once agreed, with `--background`. Replacing is one step: if the new plan cannot be registered, the old one goes on, and the message says so. Do not cancel the old plan first.

### The user's own rules

When the user states a rule for plans in general ("always leave b at 90%"), record it, and tell the user what was stored. If it is not clear whether they mean plans in general or only this one, ask first:

```bash
CLAUDE_PLUGIN_DATA="${CLAUDE_PLUGIN_DATA}" "${CLAUDE_PLUGIN_ROOT}/bin/cswap-connector-wrapper.sh" plan-rules --add "leave b at 90%" --account b@example.com --at 90
```

`--list` shows the rules and `--remove <number>` removes one. After `--add` come the user's words and then the options that carry the rule out: `--rules`, `--account`, `--at`, `--after-reset`. If no option can do it, leave them out; it is then kept as a note, and you must tell the user that the program does not carry it out. Tell the user what was stored; the command prints it.

A recorded rule never starts or changes a plan. It goes into the next proposal, marked as a recorded rule, and the user agrees to that proposal like to any other. If it conflicts with what the user says now, ask.

## After a switch

On macOS, Claude Code caches the Keychain login for about 30 seconds, so a running session picks up the new account within about half a minute; restarting Claude Code applies it at once. `cswap switch N` for the account that is already active does nothing, which is expected.
