## Why

Three faults in rare cases. A switch of `switch-at` that the user took back was counted, but a fourth switch within an hour was still made (#50). A pause said "changed by hand" when nobody had seen the result of a switch (#51). And when the clock of the Mac was set back, an account at 100% was not left although its limit had stopped a request (#46).

## What Changes

- The queue pauses also when the third switch within an hour was one of `switch-at` that was taken back
- A switch without a known result can be the reason of a change as long as nobody has seen the account from before later than 10 minutes after its start, and not 2. This holds also for a switch of an earlier queue
- Limit errors count after the clock was set back

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `account-queue`: when the queue pauses, what a switch without a known result explains, and errors after the clock was set back
- `switch-at`: errors after the clock was set back

## Impact

- Affected specs: account-queue, switch-at
- Affected code: Sources/CswapCore/QueueLook.swift, QueueReasons.swift, QueueSwitch.swift, Queue.swift, SwitchAt.swift, LimitErrors.swift
