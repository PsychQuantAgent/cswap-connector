## Context

`add-switch-plan` carries out an agreed order. This change adds when to leave an account at its reset, and what the user needs to know before and while the plan runs. The program computes and shows; the user decides.

## Goals / Non-Goals

**Goals:**

- Less quota expires unused, without more switches than the plan needs.
- The user sees every rule, assumption and possible loss before agreeing.
- The accounts and their order change only with the user's agreement.

**Non-Goals:**

- Reordering a running plan automatically.
- Deciding or comparing orders with the estimate of `add-usage-estimate`.
- Carrying out rules that the command line has no option for.

## Decisions

### The reset is the one stored while it was ahead

After a reset, cswap reports the next one, a week later. So the progress stores the 7-day reset of every account and takes a newer reading only while the stored one has not passed. The account in use is left once its stored reset has passed, at whatever reading comes next: after sleep, a restart or an unreadable cswap as well. If the reset time is unknown when the account is taken, the first reading that has one sets it. When an account is taken after it has reset, the old value is cleared, so only a reset during its own time in use counts. The watcher wakes up at the stored reset, not only at its interval.

### A condition of the user's own replaces the rule set

`--at` with a usage or a time replaces the whole rule for that account, also the switch at its reset. The user named something else, and a hidden exception would break it.

### A target is full from 99% in both rule sets

Taking an account at 99% would mean another switch almost at once. Frequent switching can get accounts flagged.

### The rule set is not stored

It is the default for accounts without `--at`, so each step already holds its rule. The name is computed from the steps. The arguments for launchd contain it and parse back to the same plan.

### The outlook takes the slowest case

`PlanOutlook` follows the order as if no account were used up before its own condition in time. An account that resets before its turn in that case may do so in the plan. What it has left is the most that can be lost, and what the accounts before it have left is what must be used first to prevent that. An order is better when it can lose less, or the same but with less to be used first. This uses only reported usage and reset times. It needs no pace, so it says "up to", not "will".

The suggested order is the account in use, then the soonest reset first. For accounts without a choice it is also tried with a move to the end after a reset, because a renewed account has a whole week and the ones behind it do not. The better of the two is shown, and only if it beats the given order.

### A question is a file, and the plan goes on

When an unused account without a choice has reset and its new window is reported, the watcher compares the confirmed order with the suggestion once and marks the reset as considered. If the suggestion is better, it writes one small text file. SessionStart and UserPromptSubmit take it with a rename, so one session gets it once, and a prompt without a question costs one system call. A new question replaces an unseen one, because it describes the newer state. The end, a cancel and a replacement remove it.

### Replacing stops the old plan first

Two watchers must never run at once. Under the registration lock, the old job is stopped, the progress is read again, and the new plan is checked against it: same account in use, no account used before, no switch in progress. Only then are the progress and the LaunchAgent file replaced and the new job started. On any failure the old file and progress are written back and the old job is started again. The accounts used before are carried over, so they stay excluded after several replacements. If launchd does not confirm that the old job stopped, nothing is replaced.

### Recorded rules are notes

`plan-rules` stores the user's words with the options that carry them out, checked by the parser of `switch-at`. No code but the command line reads them. Claude reads them for a proposal, so a rule can never start or change a plan. A file that cannot be read is reported and never overwritten.

### The conversation is written into the skill

Users do not have Foresay installed. The skill holds the steps itself and links to Foresay as their source.

## Risks / Trade-offs

- [An account is left at its reset although it has a new week] → That is the point of the default rule: the next account's quota expires sooner. `--at` keeps an account over its reset.
- [The slowest case overstates the loss] → It is shown as "up to", together with what must be used first.
- [The old job cannot be started again after a failed replacement] → The LaunchAgent file stays, so launchd starts it at the next login; the message says so.
