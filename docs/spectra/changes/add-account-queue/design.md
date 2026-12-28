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

### Reasons to ask

| Reason | Asked |
| --- | --- |
| The account in use reached `askAt` (80) in its 7-day window | once |
| It reached 95 | once more |
| It reached 95 in its 5-hour window, which resets in more than 1 hour | once |
| Another account has quota that expires before that of the account in use, in 2 days, 1 day or 12 hours | once each |
| New order, a pause | once |

Every asked point is stored with the reset time of its window, so it counts again after a reset. A question also marks all earlier points as asked, so only the latest one is asked when several have passed. An account that is taken at 80 or more gets its question at 95. If a pause or a new order is open, nothing else is asked.

A question needs an account to go to. The program offers only an account whose usage is known, that has **at least 10%** of its 7-day quota left, whose 7-day window lasts at least 1 more hour, and whose 5-hour window is not full (or resets within 1 hour). Below 10%, all open sessions would send their conversations again for little quota. Without such an account nothing is asked, and the point stays open until there is one. An account that the user names is refused only from 99%.

The issue names no percentage for the 5-hour window. At 80% it could lead to a question every few hours, against the aim to switch rarely, so only 95 counts.

### At a break, at most every 10 minutes, cswap is read once

The issue asks for stored readings. cswap already stores them: it serves a reading for some minutes before it asks again. A second store in the plugin would add nothing, and today's `usage-readings.json` holds only the account in use. So the hook reads `cswap list --json` itself, but only when 10 minutes have passed since the last look of any session, and only at a break. The answer is on the screen by then; the hook adds the time of one read, at most 5 s.

If the read fails, or cswap says that a usage is not current, that account is unknown. An unknown usage is never a reason and never offered, so nothing is asked and the next look comes 10 minutes later. When the limit is reached before that, `stop-failure` proposes the next account as it does today.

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

Claude runs `queue switch <account>` after the user's yes. It reads cswap, checks that the account in use is the one in the file and that the target is below 99%, stores the attempt, switches, reads again, writes `history.jsonl` and tells all sessions with the present notice. It refuses within **3 minutes** of the last switch and says when it can. The **third switch within 1 hour** is carried out, and then the queue pauses and asks. Both use the times in `queue.json`; `history.jsonl` is only for the user and is never read for a decision.

An attempt that was stored but not confirmed is settled by the next look: if the target is in use, it worked.

### Going on without an answer: a short look by launchd, no resident process

`queue rules --go-on` writes a LaunchAgent with `StartInterval` 120. Each start is one look: read cswap, perhaps switch, exit. All state is in the file, so a crash, a restart and sleep need no code of their own. `--wait` and `stop` remove it. While the queue is paused, a start ends at once.

It switches when the account in use reaches `leaveAt`, by default 99, to the first account that can be taken and is below `leaveAt`. The questions at 80 and 95 still come before that. So "without an answer" means: at the point where the sessions would stop. Expiring quota is only a question, never a switch. If no account can be taken, it stays. A failed switch is tried again after 1, 2, 5 and then every 10 minutes, as today.

This is the user's agreement to later switches. So only the command sets it, not the MCP tool, and only after the user said so.

### `switch-at` becomes a queue that goes round once

`queue set <accounts> --once` removes an account from the list when it is left, and ends at the last one. Where another queue pauses, it ends and leaves a report for the next session start, as today.

`switch-at --from A --to B --at N` is such a queue: two accounts, `leaveAt` N, `until`, going on without an answer, and no questions. The user named B, so B is refused only at N or at 99%, as today. All its options and exit codes stay, also `--at 100`, which needs a logged limit error, and the run in a terminal, which keeps the queue in memory and takes the same looks in a loop. One thing changes: a 5-hour window that resets within 1 hour is no reason, as in every queue.

Removed: `--account`, `--rules`, `--after-reset`, `--replace`, a time as `--at`, and `plan-rules`. Each is refused with the `queue` command that takes its place. A change to a queue needs no replacement, because every look reads the file again. The notes in an old `plan-rules.json` are printed when the first queue is set, and the file stays.

There is one queue. `queue set` and `switch-at --background` are refused while another one, or a registration of 0.7.0, has not ended.

### What 0.7.0 registered runs to its end

Its LaunchAgent has its own label and starts the program of its own version, which stays installed. The new version does not read its files. `--status` and `--cancel` run the program that the LaunchAgent names, which knows them; only a path in the plugin's data is run. If that program is gone, the LaunchAgent is shown as unreadable, and `--cancel` removes it. This is what allows the old code to be deleted. Its report at the end still reaches the next session. A question that it stored about its order does not.

### Files

| File in `.cswap` | Content |
| --- | --- |
| `queue.json` | `format`, `accounts` with known resets and asked points, `rules`, account in use, recent switches, open question, running or paused and why |
| `history.jsonl` | time, from, to, reason, and whether by an answer or by the queue |
| `next-look`, `now`, `lock` | empty |

Folder 0700, files 0600, `queue.json` written atomically. The folder is `${CLAUDE_CONFIG_DIR:-~/.claude}/.cswap`: the documentation says that settings, history and plugins move with this variable, and the login that cswap changes belongs to it too. There can be only one background look, so a second config folder can have a queue that asks, but not one that goes on.

A file that cannot be read, or has a newer `format`, is never written. `next-look` is removed, and the process that removes it tells the user once. `queue show` says what is wrong, and `queue stop` renames the file and starts nothing.

An account that is no longer in cswap is passed over and keeps its place; `queue show` says so. If it was in use, that is a switch by hand.

### Commands and MCP tools

`queue show | set <account>… [--once] | rules [--ask-at N] [--go-on [--leave-at N] | --wait] | switch <account> | pause | resume | stop`, and `--dry-run` for `set` and `rules`. `set` takes the whole order, so it also adds, removes and moves. Every change prints the queue before and after.

`cswap_queue` returns the same as `show`. `cswap_queue_change` takes `accounts` (the whole new order), `askAt` or `state` (`pause`, `resume`, `stop`). Both skill and tool description say: only at the user's request. The tool cannot set `--go-on` or `leaveAt`.

## Risks / Trade-offs

- [The question appears in one session, and the user may be in another] → New sessions get the open question, and `queue show` has it. At 95 and at the limit there is another chance.
- [Sessions with a `/loop` or a background task never ask] → As decided. If all sessions are like that, the limit is reached without a question, and `stop-failure` proposes the next account.
- [Usage can go from below 80 to the limit within 10 minutes] → Same.
- [A `Stop` hook of another plugin makes Claude go on after the question] → The question stays open; the user sees it a little early.
- [An older version in an open session meets a newer file] → `format`; it leaves the file alone.
- [launchd skips an interval while the Mac sleeps] → The next one comes within 2 minutes.
- [Removing options in a public plugin] → Only the skill uses them, and each is refused with its replacement.
