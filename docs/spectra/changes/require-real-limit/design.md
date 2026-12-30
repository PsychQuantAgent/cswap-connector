## Context

`add-plan-rules` leaves an account at 100% under `use-everything-up`, and in the last hour before its reset under `use-what-expires-first`. Claude Code writes a record to its session log when a limit stops a request. Its text names the limit and the reset, such as `You've hit your weekly limit · resets Dec 30 at 11am (Asia/Taipei)`, but not the account.

## Goals / Non-Goals

**Goals:**

- No account is left at 100% while it still answers requests.
- An error never makes the plan leave an account that it does not belong to.

**Non-Goals:**

- Limits per model, such as Fable.
- Continuing the session whose request failed.
- Use on other computers and claude.ai, whose errors are not in the logs of this Mac.

## Decisions

### An error belongs to a window with the same reset that shows at least 99%

The weekly limit is compared with the 7-day window and the session limit with the 5-hour window. Two accounts can reset at the same time, so the window must also show at least 99% itself. The text is exact to the minute, and cswap reports seconds and fractions on either side of it, so a difference of up to 60 seconds is allowed. An error counts until the reset it names, because cswap reports another reset after that.

### Errors of the first two minutes after a switch do not count

Sessions keep the login of the account before for about 30 seconds. If the next account resets at the same time, a late error would be kept and would count as soon as that account shows 99%. If the new account is really stopped in these two minutes, its next failed request counts. 

### Without a switch, errors count from the setup on

It is not known when the first account of a plan, or the source of a single switch, came into use. So errors count from the time the plan or the switch was set up. An older error could belong to an account that was in use before and resets at the same time. The cost: if the limit stopped a request before the setup, one more has to fail. A plan stores its start. A single switch stores nothing, so the date of its LaunchAgent file is used, which stays the same when launchd starts it again; without `--background` it is the start of the command.

### `--at 100` is a usage like any other, met by the same rule

A single switch and a plan ask the same function whether the account in use can be left. In a plan, `--at 100` replaces the rule set for that account like every `--at`, so it also holds over the reset. Values between 99.9 and 100 are refused, because 100 has another meaning than a percentage.

### An account at 99% or more is never taken

`--at` also says from when on a target is full. With 100 this would allow an account that shows 99%, which would have to be left almost at once. So a target is full from its `--at` on, and at the latest from 99%. This also holds for `--at` between 99 and 99.9.

### The error reaches the decision through the progress

The watcher adds what it finds to the progress, and `PlanDecision.decide` stays a pure function of the plan, the progress, one reading and the time. The progress keeps only the resets that the errors name. So an error is not lost when no account is free at that moment, after a restart, or when an agreed plan replaces the running one on the same account. A switch clears them.

### The logs are read only when an error would decide

`decide` first runs without looking. Only if it answers that nothing but a limit error is missing, the watcher looks. The first look goes back to when the account came into use, and finds the place in each file by a binary search over the times. Later looks read what was added. How far each file was read is kept in memory only: after a restart the first look is repeated, which finds the same errors.

`SessionLogReader` stays the only code that sees the logs. Only lines with the mark of an API error are decoded, and only their top-level fields count, so the same words in a conversation or in tool output do nothing.

### After an error is found, the accounts are read again

The first look can take seconds when an account has been in use for days. Someone can switch by hand in that time, and a decision on the old list would override it. So the error is kept, and the accounts are read again before anything is switched. If they cannot be read then, the next reading decides.

### In doubt it stays

Unreadable logs, an unknown text and an unknown time zone all mean that the account stays. The reset and the end time apply as before.

### A proposal does not read the logs

`--dry-run` says what the plan does from its start, and errors from before it do not count. At 100% it therefore says that it would keep waiting. With `--replace` it uses what the running plan has found.

## Risks / Trade-offs

- [The user switches by hand and sets up a plan within half a minute] → A late error of the account before counts only if both reset in the same minute and the one in use shows at least 99%.
- [At least one request fails before each switch at 100%] → This is what the user's definition of 100% costs. The dry run, the help text and the skill say so. `--at 99` avoids most of it.
- [Claude Code changes the text] → The account then stays until its reset, and the status says that no stopped request was found.
- [A terminal started with `cswap run` logs an error of another account] → It counts only if that account resets in the same minute and the one in use shows at least 99% as well.
- [Nobody uses Claude Code on this Mac after the limit is reached] → No request fails, so nothing is lost by staying.
