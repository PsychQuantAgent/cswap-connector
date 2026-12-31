## Context

`rules.leaveAt` is used in four places: `LeaveRule.state` (when an account is left), `Queue.Entry.obstacle` (whether it is offered), `Queue.asksAt` (the last question) and `Queue.refusal` (what a queue that goes on takes).

## Decisions

### One function gives the rule for an account

`Queue.leave(entry, now)` returns the rule for this account at this time: that of its own limit, or that of the queue. All four places use it. So they cannot disagree, which would make a queue take an account and leave it at once.

### The limit is for the week

The user's limits are about weekly quota. For the 5-hour window the percentage of the queue stays, or an account with a limit of 60% would be left again and again within one day.

### Steps count back from the reset

They are not times of the week, so they stay right when a reset moves. A step that is not given is the one before it; the last hour is "used up", as it is for every account today.

### For one week

The change for one week ends at the weekly reset that was known when it was made. When the reset turns out later than that, by an extra reset, the week is over too.

### Skip is not a limit of 0

The issue describes it as one. But the user can still name a skipped account, and then its usual limit has to hold: with a limit of 0 the queue would ask at once whether to leave it again. So a skip only decides whether the account is offered.

### A file of its own, written first

`queue stop` removes `queue.json`, so the limits are in `limits.json`. What the last change replaced is in the same file, so that the limits and the way back are written in one step. It is written before `queue.json`; when that fails, the old one is written back. After a crash in between, the limits are the new ones and `undo` takes them back.

### Older versions

A queue with a limit for one of its accounts is written with format 2. Version 0.8.0 does not touch a newer format: it pauses and says so. Without limits the format stays 1.

### Undo restores what the user set

Order, rules, limits, and the state when the change was `pause`, `resume` or `stop`. It does not bring back old usage, questions or the account in use. An account whose week has reset since then stays at the end. `undo` is a change too, so a second one brings the change back.

## Risks

- More freedom without a question: a changed limit in a queue that goes on needs the dialog, in both directions, because a lower one makes it switch earlier. A skip needs none: the accounts that follow were agreed to in this order.
