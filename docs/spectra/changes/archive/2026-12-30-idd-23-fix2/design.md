## Context

The archived change `add-account-queue` describes how the queue is built. This file has only what is decided differently or in addition.

## Goals / Non-Goals

**Goals:** no switch without agreement, also with old readings, slow or failed switches, several processes and crashes; the limits on frequent switching hold for all switches of the plugin.

**Non-Goals:** protection against programs that run as the same user; which hook delivers a notice; the wrapper.

## Decisions

### Each change of the queue has a mark

Every change that the user makes gives the stored queue a new random mark. A look that notes usage or a reset leaves the mark as it is. The dialog binds the yes to this mark, the resolved change, the state, the rules, the account in use and the set of accounts. So a change that was taken back is noticed too, and a reset is not. Comparing the text of the dialog is not enough, because it is rounded.

### A list without the lock is used only for the queue that was there

A reader without the lock remembers the queue before it calls cswap and stores its list only when the queue is still equal. The other way, to read with the lock, would hold up every other process for as long as cswap needs.

### Three states of a switch

An attempt is open, has failed for certain, or is unknown. Only an unknown one can take effect later, and only for 10 minutes; `cswap switch` itself is ended long before that. An unknown one counts for the 3 minutes from its start. When a queue is stopped or replaced while an attempt is unknown, or someone switches to a third account meanwhile, the history keeps it, because it must still count.

### The history decides what was written

A look adds the switches of the last hour from the history to those of the queue. A line for the same attempt is not written again, and a notice only together with the line. So a crash between history, notice and queue repeats nothing. The report of a queue that ends is written before the queue; after a crash in between, a report about an end time that has passed can come twice, which is better than never.

### `switch-at` in a terminal has the 3 minutes, not the hour

It waits, because the user named this one switch and a refusal would end it. The pause after three switches asks the user, and here the user has just said it.

### One percentage decides who is left and who is taken

`LeaveRule.takesBelow` is the percentage at which the queue leaves an account, or 99% when that is higher. The next account that is shown, the one in a question and the one that a background look takes all use it. `queue switch` uses it only when the queue goes on without an answer: otherwise the user has named the account, and their choice counts below 99%. Before, only the background look knew a lower percentage, so with 60% an account at 65% was shown as the next one and never taken.

The same percentage is the last point at which a queue that waits asks. The stored usage of the last question replaces a mark for each point: a point is due when it lies above that usage and is reached. So the points can change at any time, and none is asked about twice.

### Random sequences

The test has its own account of what the user agreed to and of what cswap did, and does not look at what the queue has stored to decide what is allowed. A stop of the program is a copy of its files at that moment, put back when the step has ended. A seed gives the same sequence each time and is printed with the steps on a failure.

## Risks / Trade-offs

- A yes is refused more often, for example when a switch happens while the dialog is open. The tool says so, and asking again is one call.
- After three switches in an hour the queue pauses after each further one until the hour is over.
- `switch-at` that is stopped between its switch and the history leaves no line there.
