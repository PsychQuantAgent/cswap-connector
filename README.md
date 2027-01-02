# cswap-connector

A Claude Code plugin that connects to [claude-swap](https://github.com/realiti4/claude-swap) (`cswap`), a multi-account switcher for Claude Code subscriptions.

- **At session start**, Claude sees which account is active and how much 5-hour, weekly and per-model quota each account has left, with reset times, and an estimate of when the active account runs out.
- **Mid-session**, Claude can re-check through three read-only MCP tools: `cswap_usage`, `cswap_switch_preview`, and `cswap_settings`, which shows cswap's own auto-switch settings, such as its thresholds, and which accounts are disabled. `cswap_settings` came with 0.8.0.
- **When you use several accounts in turn**, a switch queue keeps their order and switches to the next one by itself at the limit that you set. You can see and change it at any time through MCP or a command.
- **When you want to hear about it earlier**, a reminder on an account tells you when it has used so much of its week, while a queue runs. Without one, the plugin says nothing about percentages.
- **After a rate-limit failure**, you get one desktop notification per session, and Claude proposes an account on your next message. While a switch queue runs, the notification names the account that comes next, and the queue switches by itself. Without a queue Claude proposes the account that cswap's own strategy would choose, if there is one. When that account has a small plan (Pro, Team or Free), one with a larger plan is proposed instead: a small one is soon used up, and then the next switch follows. If there is a reason against every larger one, for example that it is full, resets within an hour or has used up Fable, the small one is proposed with these reasons.
- **When you ask for it**, Claude can set up one switch in advance: "when this account reaches 99%, switch to b@example.com". After such a switch or one of the queue, running sessions learn about it, and sessions that the old account's limit stopped go on.

An account is switched only after you agreed: to a switch queue with its order and limits, to a switch that you set up in advance, or to one switch that you asked for. No hook and no MCP tool switches. The plugin never changes a setting of cswap. Spending another account's quota is your decision.

### The switch queue

| Word | Meaning |
|---|---|
| **Switch queue** | A list of accounts that you use in turn. At the limit of the account in use, it switches to the next one by itself |
| **Limit** | How much of its week an account may be used. The queue switches there. An account without one of its own has the default limit, 98%. The default limit belongs to the queue, and a new queue begins with 98% again |
| **Reminder** | A tag on one account, such as "at 80%". It tells you something once in each week of the account and changes nothing: the switch still comes at the limit. An account without this tag reminds you of nothing |

Tell Claude which accounts belong to the queue, or use the command:

```
cswap-connector queue show
cswap-connector queue set a@example.com b@example.com c@example.com [--once] [--dry-run]
cswap-connector queue add <account> [--at <place>] | remove <account> | move <account> <place>
cswap-connector queue limit <account> <pct> [--last-day <pct>] [--last-hour <pct>] [--this-week]
cswap-connector queue limit <account> --none [--this-week]
cswap-connector queue limit --default <pct>
cswap-connector queue remind <account> [<pct> ...] [--before-reset] | --none
cswap-connector queue skip <account>
cswap-connector queue switch <account>
cswap-connector queue undo
cswap-connector queue pause | resume | stop
```

**Which account.** `<account>` is the number in `cswap list` (not the place in the queue), the alias or the email address. `queue show` prints that number in front of the address; the place in the queue is a word, such as `3rd`. Two accounts can have one email address, for example a personal one and one of a team. Then the email address alone is refused, and the answer names both with their numbers. Such accounts are shown with their plan, as in `a@example.com (Team)`, or with their number when the plans are the same.

**What it shows.** `queue show` draws the queue as a line: the account in use, those that wait, and below them those that rest because they cannot be used now.

```
In use  > 1 a@example.com   ████████░░░░░░░░░┊··  38%, until 85%
          |                 95% from Sat 01:00, used up from Sun 00:00,
          |                 resets Sun 01:00
          v
Next      2 b@example.com   ░░░░░░░░░░░░░░░░░░┊·   1%, until 90%
          |                 used up from Sun 15:00, resets Sun 16:00
          v
3rd       4 d@example.com   usage unknown

--- Resting, back in the queue after their reset ---
          3 c@example.com   100%  full, back Mon 17:00 at the end
```

The bar is the week of the account: `█` is used, `░` may still be used, `┊` is where the account is left, and `·` stays unused. An account that comes back before its week has reset, for example when its 5-hour window ends, keeps its place: it has the place that it has now in front, and its line says `back Mon 14:00 at its place`. Long addresses are shortened when a line would be longer than 80 characters.

**Order.** The account whose week resets first comes first. An account whose week has reset goes to the end. A full account is passed over and keeps its place. The order changes only like this, or when you change it. If a reset comes at another time than expected, the queue proposes a new order, and keeps the old one until you have chosen.

**Limits of single accounts.** An account can have a limit of its own, for example 85% of its week, 95% in the last 24 hours before its weekly reset, and all of it in the last hour:

```
cswap-connector queue limit b@example.com 85 --last-day 95
```

This account is then left at its limit and not at the default one (98%, or what `queue limit --default` set). It is not offered at its limit, or when less than 10% may still be used, and is offered again when the limit rises. Without `--last-hour` it may be used up in the last hour, because what is left then is lost. `100` means the limit itself, as explained below. The limit is for the week; for the 5-hour window the default limit holds. `--this-week` ends at the weekly reset of the account, which cswap has to report. Limits stay when the queue ends. When the account in use has reached its weekly limit, one below 100%, and no other account is offered, you are told once, with the reasons; it stays in use, and the queue switches when an account is offered again.

**Not this time.** `queue skip <account>` leaves an account out until its weekly reset. It keeps its place and its limits. `queue limit <account> --none --this-week` ends the skip.

**Undo.** `queue undo` takes back the last change of the order, a limit, a reminder or a skip, and the last `pause`, `resume` or `stop`. A second one brings the change back. It never switches an account, and it never brings a cancelled `switch-at` back.

**It switches by itself.** At the limit of the account in use, the queue switches to the next account, for all sessions of this Mac. Nobody confirms these switches, so you agree once, before: when Claude sets up or resumes a queue, Claude Code asks you in a dialog with the order and the limits, and only your yes there counts, for one hour. While the queue runs, it asks again before Claude adds an account, changes the order, changes the limit of an account or ends a skip, or lowers the default limit. The command asks nothing, because whoever runs it has decided.

A limit of `100` means that the limit was really reached, not that 100% is shown: the account shows at least 99%, and Claude Code's session logs hold the error of a request that the limit stopped. For all of this, macOS starts a short look every minute, which ends by itself, and at once when it is too early to read cswap again. It exists only while there is a queue.

**Reminders.** Without a reminder the queue says nothing about percentages. With one, a line can appear when Claude has finished an answer and nothing is running in the background:

```
cswap-connector queue remind a@example.com 80 90
```

```
cswap queue: a@example.com has used 81% of its week, which resets Fri 14:00. At 98% the queue switches to b@example.com, which has 60% left.
```

It comes once on the whole Mac for each percentage, while a queue runs and this account is in use. What has passed already when you set it, or when the account comes into the queue, does not come. A reminder at or above the limit that holds at that time does not come, because the queue has left the account by then. With `--before-reset` you are also told 2 days, 1 day and 12 hours before the quota of this account expires, while another one is in use and this one resets first. You need not answer a reminder, and Claude does not go on because of it. Reminders belong to the account, like limits, and stay when the queue ends.

**What you are always told,** also without a reminder, because you have to do something: an account has to be signed in again, the queue has paused and why, the account in use has reached its weekly limit (one below 100%) and no other one is offered, the switch at the limit has failed more than once, or the resets have changed and the queue proposes a new order.

**Which accounts are offered.** An account is offered only with at least 10% of its week left, and not in the last hour before its reset. An account at its 5-hour limit is passed over until that window has reset. So is one that has used the default limit (98%) or more of either window, because it would be left again at once. `queue switch` refuses such an account too.

**An account that has to be signed in again** keeps its place and is passed over. At a break, one line names all such accounts of the queue, in its order, and those whose login ends within 3 days:

```
cswap queue: b@example.com has to be signed in again before its turn (`cswap login 2`). Run it in a terminal of its own. The account in use stays.
```

It comes every 12 hours when one of them would be next, otherwise once a day, and stops when the login is there. Nobody but you can sign in: the plugin only reads what `cswap list` says about the login. The accounts block at the start of a session says it for every account, also without a queue.

**cswap is read more often near a percentage that matters:** every 10 minutes while the account in use is more than 15 points below the next one, every 2 minutes from there, and every minute from 5 points before it. Those are the percentages of its reminders, and the limit at which the queue leaves it. More often shows nothing new, because cswap keeps each reading for at least a minute.

**Switches are kept rare,** because frequent switching can get accounts flagged. There are at least 3 minutes between two switches, counted from the moment cswap reported the switch. After 3 switches within an hour the queue pauses and tells you, and until the hour is over it does so again after each further switch. A failed switch is tried again after 1, 2, 5 and then every 10 minutes. A switch of which it is not known whether it worked counts too, from its start. If you switch by hand, or a `switch-at` in a terminal does, the queue pauses and tells you which; it never switches back. A switch that cswap reported as done is the queue's own, however late the queue sees it, also after a sleep of the Mac. When nobody knows whether a switch worked and its target is in use more than 10 minutes after its start, the queue pauses and says so. It also pauses when the account in use is not in the queue. The switches of the last hour, also those of `switch-at`, count for a new queue after `queue stop`.

- `--once` makes a queue that goes round once: each account is dropped when it is left, and the queue ends at its last account.
- `queue set` on a queue that exists changes the order and keeps the limits and reminders. `--dry-run` shows the result and stores nothing.
- The queue is stored in `~/.claude/.cswap/queue.json`, and its switches in `history.jsonl` beside it. `limits.json` has the limits and what `undo` needs (`CLAUDE_CONFIG_DIR` moves all three). Only you can read them. If `queue.json` or `limits.json` cannot be read, the queue pauses and nothing is switched.
- Sessions that are still open with version 0.8.0 do not know limits. When an account of the queue has one or is skipped, such a session cannot use the queue, says so when you ask it about the queue, and switches nothing.
- There is one queue at a time, and no `switch-at --background` beside it. With several Claude config folders, only one of them can have a switch queue.
- Until 0.10 a queue could wait for your answer before each switch. Such a queue is paused after the update and tells you so once. When you let it go on, it switches by itself. `queue rules` is gone: `--leave-at` is now `queue limit --default`, `--ask-at` is a reminder, and `--go-on` and `--wait` have no successor. A session that is still open with 0.10 does not know reminders: when it changes the queue, a limit or the pause, the reminders are lost. Restart such sessions, or set the reminders again.
- When the numbers of the accounts in cswap have changed since the queue was shown, a number is refused once, so that it does not mean another account than you thought. This holds for `switch-at` too.

Everything except the switch itself is also possible through the MCP server:

| Tool | |
|---|---|
| `cswap_queue` | shows the queue: the order, whose turn it is, what is used, resets in your local time, the next account, the limits, the reminders, the last switches. It answers from what was read in the last 5 minutes, and says when that was; when cswap does not answer, it shows the last known usage |
| `cswap_queue_change` | `set`, `add`, `remove`, `move`, `limit`, `defaultLimit`, `remind`, `skip`, `undo`, `pause`, `resume`, `stop`; shows the queue before and after. Setting up or resuming a queue, or giving a running one another account, order, limit of an account or lower default limit, needs your yes in a dialog. The yes counts only for what the dialog showed: if the queue has changed meanwhile, nothing is changed |

Claude can also keep your own rules for later queues, such as "always remind me at 70%":

```
cswap-connector plan-rules --add <text>
cswap-connector plan-rules --list | --remove <number>
```

They are stored on this Mac in your words. Claude reads them before it proposes a queue. The program itself does not use them, and a rule never sets or changes a queue.

### Switch at a given usage

`switch-at` waits until the active account reaches the usage you name, switches to the account you name, and ends:

```
cswap-connector switch-at --from <account> --to <account> --at <pct> [--until <time>] [--interval <seconds>] [--background | --dry-run]
cswap-connector switch-at --status | --cancel
```

- It compares `--at` with the higher of the 5-hour and 7-day windows. A 5-hour window that resets within an hour, or whose reset is not known, and per-model windows are not counted.
- `--at 100` means that the limit was really reached, not that 100% is shown. It switches after the 5-hour or weekly limit has stopped a request, so at least one request fails. It is recognised as described for the queue above.
- An account at 99% or more is never switched to, also with a higher `--at`.
- It never moves on to a third account and never switches back. If the target's usage cannot be read, it waits until it can. If `cswap switch` fails, it tries again after 1, 2, 5 and then every 10 minutes. When nobody knows the result of 3 attempts within an hour, for example because cswap does not answer, it ends and says so; an attempt that has certainly failed does not count. Because frequent switching can get accounts flagged, it also waits until 3 minutes after the last switch that the plugin made. Right before the switch it reads the accounts again, and it stores the start in `history.jsonl`; when that is not possible, it does not switch. When it sees only later that its switch worked, it completes that line, or says why it cannot. If you go back by hand after its switch, it does not switch again. It ends without switching if you switch by hand, if the target is full or no longer in `cswap list`, or at `--until` (by default, the 7-day reset of `--from`).
- The switch affects all Claude Code sessions on the machine.
- Without `--interval` it reads cswap every 10 minutes while the account is more than 15 points below `--at`, every 2 minutes from there, and every minute from 5 points before it.
- Claude sets it up only when you name the target account and the threshold, and uses `--background`: a LaunchAgent starts a short look every minute, or every `--interval` seconds, also after the session closes and after a restart, and it is removed when the switch was made. Inside, it is a queue of two accounts that goes round once and reminds of nothing, so only one can run at a time, and none beside a queue.
- Ask Claude for its status, or to cancel it. Cancel it, and stop a queue, before you uninstall the plugin, because uninstalling deletes the binary they run.
- When it has ended, the next Claude Code session start tells Claude once, in a report that starts with `cswap switch report:`.
- The exit code and the last line say what happened; `cswap-connector switch-at --help` lists the codes.

### What running sessions see after a switch

After each switch of the queue or of `switch-at`, Claude gets one or two sentences: from which account to which, why, how much of the new one was used, and that nothing needs to be done.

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
- After a switch that you make yourself with `cswap switch`, sessions are not told. A queue notices it at its next look, pauses and tells you.
- Sessions that were open while the plugin was updated need `/reload-plugins` once.

### Estimate of when the account runs out

Below the active account, the block at session start and `cswap_usage` show a line like this:

```
estimate: 7d reaches 100% about 12-29 16:10 (12-29 13:15 to 12-30 02:40), at the current pace of this Mac
```

`switch-at --status` shows it too while a switch is registered. It says "not before its reset" when the reset comes first, "probably not before its reset" with the earliest time when only a faster pace would reach the limit before, and "not enough data yet" until the percentage of the account has changed twice while it was in use.

- **How.** The connector reads the time, model and token counts of your requests from Claude Code's session logs on this Mac, weighted by API price. A kernel regression over the last 24 hours gives the pace now. The percentages that cswap reports show how much use equals 1%.
- **It is an estimate, and the range is rough.** In a replay of 28 days on one Mac, the use of the next hour lay in the range 81% of the time. Further ahead it says less, because you may work faster or slower later.
- **It only sees this Mac.** Use from another computer or claude.ai is missing. When the percentage rises clearly more than the local use explains, the line says that the estimate is probably too late. A terminal started with `cswap run` is counted as use of the active account.
- **It never decides a switch.** `switch-at` and the queue use only the percentages and reset times that cswap reports and, for 100%, the limit errors that Claude Code logged.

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

After an update, open Claude Code sessions keep the version they started with, and new sessions use the new one. Each version has its own program, so they do not get in each other's way. A queue, or a switch in advance, uses the newest version. A switch or plan that 0.7.0 or older registered stays with that version until it ends; `switch-at --status` and `--cancel` still reach it, also when only its job in launchd is left, and no queue can be set before. A version that was not used for 14 days, is not registered and does not run is removed. (Versions up to 0.6.0 shared one file in `bin/` of the plugin data directory. Newer ones leave it alone, because old sessions and registrations may still use it.)

## What it does and does not touch

- The hooks and the MCP server run only `cswap list --json`, `cswap auto --once --dry-run --json` and, for `cswap_settings`, `cswap config list --json`. None of them changes cswap's state.
- At the end of an answer, a hook looks at the queue. Without a queue, or before the next look is due (1 to 10 minutes after the last one), it starts no program.
- For the estimate, it reads Claude Code's session logs (`~/.claude/projects`, or under `CLAUDE_CONFIG_DIR`) in a short background process that a session start, `cswap_usage` or `switch-at --status` starts. The first read covers 48 hours; later ones only what was added. It keeps times and numbers: use per minute, how far each file was read, hashes of request ids, and the percentages of the active account with its email address and the id of its organization, which tells two accounts with one address apart. It never stores, prints or sends prompts, replies, tool output, project names or paths.
- A switch in advance, or a queue, reads the same logs for limit errors, only while the account in use shows at least 99% and only the limit itself counts: first back to when the account was taken or the switch was set up, then only what was added. It keeps the reset times that the errors name, and nothing else.
- `switch-at`, `queue switch` and the background look of a queue also run `cswap switch <number> --json`, with the number from the list that they have just read, and check afterwards that the right account is active. No hook and no MCP tool does.
- After a switch, a stopped session gets one message through its own inbox socket on this Mac, from a process that its own hook started. No other session gets a message.
- Every failure (cswap missing, an error, a 5-second timeout, an unsupported version) produces at most one line and never blocks a session. `switch-at` is not a hook: it retries failed reads and reports its outcome in its exit code.
- Writes the queue and its history to `~/.claude/.cswap`, and everything else under the plugin data directory: the downloaded binary of each version in use (`versions/`), the data for the estimate (`usage-*`, up to 8 days), a report of how a switch in advance or a queue ended (deleted when shown), which session showed a notice of the queue (`queue-shown`, deleted with the next prompt), your recorded rules (`plan-rules.json`), a short-lived proposal file per session that is deleted when delivered or after 30 minutes, the notice of the last switch with one empty file per session or agent that has seen it (`switch-notice`), and one small file per session that a limit has stopped (`stopped`), with the time and the reset and nothing of the conversation. For `switch-at --background` and a queue it writes one LaunchAgent, `~/Library/LaunchAgents/com.psychquantagent.cswap-connector.queue.plist`, and removes it when it is no longer needed.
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
