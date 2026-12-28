## Context

Issue #23 holds what the user decided. This file says how it is built, and where it goes beyond the issue. The issue is not repeated in full.

Checked on 2026-12-28 with Claude Code 2.1.358, a fake API server and a config folder of its own, and in the [hooks documentation](https://code.claude.com/docs/en/hooks):

| Question | Result |
| --- | --- |
| Can `Stop` show a line without making Claude go on? | Yes, with `{"systemMessage": "…"}`. The user sees `Stop says: …` under the answer. No further request is sent. `decision: block` and `additionalContext` make Claude go on, so they are not used. |
| Background sessions? | The same. The line is in the conversation when the user opens the session. |
| `claude -p`? | A message of type `informational`. Nobody may be reading it. |
| Does Claude see the line? | No. It is in no later request. The output of `UserPromptSubmit` is in the next one. |
| What does `Stop` get? | `background_tasks` and `session_crons`, both empty lists when nothing runs. The documentation gives them only "when the task registry is reachable". |
| How many sessions work? | `claude agents --json` lists them with `status: busy`. It is the [documented way](https://code.claude.com/docs/en/agent-view), took 0.6 to 0.9 s on a busy Mac, and starts no background service. |

## Goals / Non-Goals

**Goals:** one mechanism for the queue, a plan and a single switch; no resident process; nothing at an ordinary end of an answer but a few file tests; a file that can always say why the queue does what it does.

**Non-Goals:** ranking accounts by anything but their reset; estimates as a reason; counting per-model windows; knowing whether the user regards a task as finished.

## Decisions

### The order is a list, and a reset moves an account to its end

`accounts` is the list the user agreed to. When the 7-day window of an account resets, the account moves to the end. The next account is the first one in the list that is not in use and can be taken. So the account whose quota expires first is always tried first, a full account keeps its place, and there is no position to store. An order that the user changed by hand stays as it is.

The program compares the list with the reset times only when a reset time is another one than expected, by more than 1 hour: 7 days after the last one, or unchanged. Then it stores the new times and, if sorting by them gives another order, asks about it. Times within 1 hour of each other count as the same; `queue set` names such accounts so that Claude asks which one is first.

### One look, used by everything

`QueueLook` is a pure function of the queue, one account list and the time. It returns the queue as it is now (resets taken into account) and one of: nothing, a question, a switch that is due, a pause, an end. The `Stop` hook shows the question. The background step carries out the switch. `queue show` and `--dry-run` print the result.

It checks first which account is in use. If cswap names another one than the file, someone switched by hand: the queue pauses and asks. No active account in the list means that cswap could not tell, so nothing happens. This also covers a restart of the Mac, because nothing is kept in memory.

### An account is its email address and its organization

Two accounts can have one email address, for example a personal one and one of a team. `cswap switch <email>` then fails, and a number can change when the user moves accounts. So everything that is stored or compared uses the pair of email address and `organizationUuid`; cswap 1.9.0 tells accounts apart in the same way. An empty organization is the personal account. An older cswap has no such field, and then the email address decides alone.

It is stored as one text, `a@example.com <organizationUuid>`, in the fields that had the email address before. So the history, the percentages and a queue from before are read as they are, and take over the organization at the next look. If two accounts fit, the queue pauses until its order is set again.

A switch runs `cswap switch <number>` with the number from the list just read, and counts only if this identity is active afterwards. The user and Claude can name a number, an alias or an email address; it is looked up once. The queue keeps the last list of cswap (identity, number, plan, alias), so it can show and find names without cswap. A shown name has the plan or the number only when the email address does not say enough.

### Reasons to ask

| Reason | Asked |
| --- | --- |
| The account in use reached `askAt` (80) in its 7-day window | once |
| It reached 95 | once more |
| It reached 95 in its 5-hour window, which resets in more than 1 hour | once |
| Another account has quota that expires before that of the account in use, in 2 days, 1 day or 12 hours | once each |
| New order, a pause | once |

Every asked point is stored with the reset time of its window, so it counts again after a reset. A question also marks all earlier points as asked, so only the latest one is asked when several have passed. An account that is taken at 80 or more gets its question at 95. A pause or a new order is told first; the next question comes at a later look.

In the last hour before the 7-day reset of the account in use, its 7-day usage is no reason: the user decided for the plans that this quota may be used up. For the same reason a queue that goes on leaves the account in that hour only when its limit was really reached.

A question needs an account to go to. The program offers only an account whose usage is known, that has **at least 10%** of its 7-day quota left, whose 7-day window lasts at least 1 more hour, and whose 5-hour window, if it has one, is not full. An account at its 5-hour limit is offered again after that window has reset. Below 10%, all open sessions would send their conversations again for little quota. Without such an account nothing is asked, and the point stays open until there is one. An account that the user names is refused only from 99%.

The issue names no percentage for the 5-hour window. At 80% it could lead to a question every few hours, against the aim to switch rarely, so only 95 counts.

### At a break, at most every 10 minutes, cswap is read once

The hook reads `cswap list --json` itself, but only when 10 minutes have passed since the last look of any session, and only at a break. The answer is on the screen by then; the hook adds the time of one read, at most 5 s.

If the read fails, or cswap says that a usage is not current, that account is unknown. An unknown usage is never a reason and never offered, so nothing is asked and the next look comes 10 minutes later. When the limit is reached before that, `stop-failure` proposes the next account as it does today.

What a look read is stored with its time in `queue.json`. Every other read of cswap by the plugin (a session start, `cswap_usage`) brings the stored queue up to date in the same way, when the lock is free. So the queue can be shown when cswap does not answer. `queue show` and `cswap_queue` answer from the file, with "Usage as of 14:32". Only when that is more than 5 minutes ago do they read cswap once, for at most 5 s. If that fails, they show the stored usage and say why it is not newer.

### The fast way out needs a clock, and two files give one

`next-look` is an empty file whose modification time is the time of the next look. It exists only while there is something to look for. For `queue-ask` the wrapper does this, with builtins only:

1. No `next-look`: exit. This is every Mac without a queue.
2. Write the empty file `now` and compare: `[ now -nt next-look ]`. Not newer: exit.
3. Start the program.

Measured: 9 to 11 ms, the same as an empty script. The lines come after those of `switch-notice`, which stay first. The program then leaves at once unless both lists of `Stop` are there and empty. A missing list means unknown, which is no break.

### The question is claimed before it is shown

`lock` guards every read and change of the file. The hook does not wait for it: a second session that ends its answer at the same moment leaves. The first one stores the question in `queue.json` and prints it after that. If it is stopped in between, the question is lost for that session but still open in the file.

The program also notes, in the plugin's data and under the session, that this session showed the question. Its next prompt gives Claude the question and the command, once, if the question is still open. If the prompt does not answer it, Claude goes on with the prompt. Other sessions are not asked. New sessions get one line about the queue and its open question, because the line may be in a session that nobody looks at.

Sessions of `claude -p` and the SDK are skipped, so that a script does not use up a question. The only sign is `CLAUDE_CODE_ENTRYPOINT`, which starts with `sdk`. It is not documented; if it is missing, the question is shown.

### Other sessions still working

Only when a question is shown, the hook runs `claude agents --json`, for at most 3 s, and counts entries with `status: busy` without its own session. If that fails, the line says "How many other sessions are working is not known". Sessions of another config folder are not in the list.

### The switch after an answer

Claude runs `queue switch <account>` after the user's yes. It reads cswap, checks that the account in use is the one in the file and that the target is below 99%, stores the attempt, switches, reads again, writes `history.jsonl` and tells all sessions with the present notice. It refuses within **3 minutes** of the last switch and says when it can. The **third switch within 1 hour** is carried out, and then the queue pauses and asks. Both use the times in `queue.json`. A new queue or `switch-at` takes the switches of the last hour from `history.jsonl`, which stays when a queue is stopped: a new queue does not make frequent switching less of a risk.

An attempt that was stored but not confirmed is settled by the next look: if the target is in use, it worked.

### Going on without an answer: a short look by launchd, no resident process

`queue rules --go-on` writes a LaunchAgent with `StartInterval` 120. Each start is one look: read cswap, perhaps switch, exit. The job has no `ProcessType`: with `Background`, a busy Mac slowed one read of cswap from half a second to 12 seconds, and every look timed out. All state is in the file, so a crash, a restart and sleep need no code of their own. `--wait` and `stop` remove it. While the queue is paused, a start ends at once.

It switches when the account in use reaches `leaveAt`, by default 99, to the first account that can be taken and is below `leaveAt`. `leaveAt` can be 40 to 99.9, or 100, which means that the limit was really reached: the account shows at least 99%, and Claude Code logged the error of a request that this limit stopped. The logs are read only when that decides, and only from the last look on. The questions at 80 and 95 still come before that. So "without an answer" means: at the point where the sessions would stop. Expiring quota is only a question, never a switch. If no account can be taken, it stays. A failed switch is tried again after 1, 2, 5 and then every 10 minutes, as today.

This is the user's agreement to later switches. In the MCP tool it is a parameter of its own, `goOnWithoutAnswer`, whose description says that it is only for a user who said this clearly in the conversation. The user also confirms it in a dialog (next section). The answer says in plain words what it means.

A newer version of the plugin puts its own program into the LaunchAgent at the next session start. Otherwise a queue that goes on for months would keep the program of the version that set it.

### Claude cannot let the queue go on by itself: the user confirms it in a dialog

A call of `cswap_queue_change` after which the queue can do more by itself than before opens a dialog of Claude Code ([MCP elicitation](https://code.claude.com/docs/en/mcp#respond-to-mcp-elicitation-requests)). It shows the order, the account in use and the percentage in three lines, because Claude Code 2.1.358 shows no more and cuts each line at the width of the window. In `claude -p` it closes the dialog by itself, which changes nothing. Whether a call needs it follows from the queue before and after, not from the action, so that no other action can be a way around it.

The user agreed to certain accounts, in an order, down to a percentage, and for a queue that runs. No dialog is needed only when the queue ran and went on before, `leaveAt` is not lower, the accounts are the same or some of the same in the same order, and `once` was not taken away. So `resume`, `add` and a new order ask, and removing an account or a higher `leaveAt` do not. Setting a paused queue to go on asks too, and `resume` asks again. The queue before and after come from the same look, so an account that the queue itself has moved to the end after a reset is in the same place in both.

Two kinds of client are served, because Claude Code 2.1.323 and later ask a stdio server for protocol revision 2026-07-28, in which a server sends no requests:

| Client | How the user is asked |
| --- | --- |
| Revision 2026-07-28 | The call is answered with an input request. The client asks the user and repeats the call with the answer. |
| Older | The server sends `elicitation/create` during the call. |

In both, the text that the user saw comes back with the answer. The server works out the change again under the lock and stores it only when its text is still the same. A usage or a time that changed meanwhile does not matter, because the text has none. The lock is not held while the dialog is open. The answer to the dialog is valid for 1 hour.

Declined, closed, not possible or failed: nothing is changed. If the client has no dialog, the answer names `queue rules --go-on`, so that the user can still do it. The command itself has no dialog. The skill says that Claude must not use it after a no.

### `switch-at` becomes a queue that goes round once

`queue set <accounts> --once` removes an account from the list when it is left, and ends at the last one. Where another queue pauses, it ends and leaves a report for the next session start, as today.

`switch-at --from A --to B --at N --background` is such a queue: two accounts, `leaveAt` N, an end time, going on without an answer, and no questions. The user named B and N, so B is refused only at N or at 99%, and N holds exactly, also in the last hour before the reset. The run in a terminal and `--dry-run` keep their loop and use the same rules to decide. All options and exit codes stay. One thing changes: a 5-hour window that resets within 1 hour is no reason, as in every queue.

`--background` carries out the first look itself, before it returns. So nothing has to wait for launchd to know whether the switch was due already.

Removed: `--account`, `--rules`, `--after-reset`, `--replace`, and a time as `--at`. Each is refused with the `queue` command that takes its place. A change to a queue needs no replacement, because every look reads the file again. `plan-rules` stays: it holds the user's rules in their own words, and the skill reads them before it proposes a queue.

There is one queue. `queue set` on a queue that exists sets its order and keeps its rules. `queue set --once` and `switch-at --background` are refused while another queue has not ended, and all of them while a registration of 0.7.0 has not.

### What 0.7.0 registered runs to its end

Its LaunchAgent has its own label and starts the program of its own version, which stays installed. The new version does not read its files. `--status` and `--cancel` run the program that the LaunchAgent names, which knows them; only a path in the plugin's data is run. If that program is gone, the LaunchAgent is shown as unreadable, and `--cancel` removes it. This is what allows the old code to be deleted. Its report at the end still reaches the next session. A question that it stored about its order does not.

### Files

| File in `.cswap` | Content |
| --- | --- |
| `queue.json` | `format`, the last list of cswap for the names, `accounts` with the last usage, resets and asked points, `rules`, account in use, recent switches, open question, running or paused and why |
| `history.jsonl` | time, from, to, reason, and whether by an answer or by the queue |
| `next-look`, `now`, `lock` | empty |

Folder 0700, files 0600, `queue.json` written atomically. The folder is `${CLAUDE_CONFIG_DIR:-~/.claude}/.cswap`: the documentation says that settings, history and plugins move with this variable, and the login that cswap changes belongs to it too. There can be only one background look, so a second config folder can have a queue that asks, but not one that goes on.

A file that cannot be read, or has a newer `format`, is never written. `next-look` is removed, and the process that removes it tells the user once. `queue show` says what is wrong, and `queue stop` renames the file and starts nothing.

An account that is no longer in cswap is passed over and keeps its place; `queue show` says so. If it was in use, that is a switch by hand.

### Commands and MCP tools

`queue show | set <account>… [--once] | add <account> [--at <place>] | remove <account> | move <account> <place> | rules [--ask-at N] [--leave-at N] [--go-on | --wait] | switch <account> | pause | resume | stop`, and `--dry-run` for `set`, `add`, `remove`, `move` and `rules`. Places count from 1. Every change prints the queue before and after.

`cswap_queue` returns the text of `show` and then JSON. `cswap_queue_change` has one parameter `action` with the same names, except `show` and `switch`. Both go through `QueueChange`, so a check exists once. The first three tools have the annotation `readOnlyHint`. The change tool is not marked as idempotent: `move` or `add` twice is not the same as once. MCP servers sometimes fail to connect on a busy Mac; then the command does the same. The server reads neither cswap nor the queue before the first call of a tool.

## Risks / Trade-offs

- [The question appears in one session, and the user may be in another] → New sessions get the open question, and `queue show` has it. At 95 and at the limit there is another chance.
- [Sessions with a `/loop` or a background task never ask] → As decided. If all sessions are like that, the limit is reached without a question, and `stop-failure` proposes the next account.
- [Usage can go from below 80 to the limit within 10 minutes] → Same.
- [A `Stop` hook of another plugin makes Claude go on after the question] → The question stays open; the user sees it a little early.
- [An older version in an open session meets a newer file] → `format`; it leaves the file alone.
- [launchd skips an interval while the Mac sleeps] → The next one comes within 2 minutes.
- [Removing options in a public plugin] → Only the skill uses them, and each is refused with its replacement.
