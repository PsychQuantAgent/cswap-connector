## Why

The last check of limits, `skip` and `undo` left 17 cases open (#39). In none of them is an account switched without the user, but some answers are wrong, and one case can leave a queue without its background job.

## What Changes

- After a rate limit, an account that the user keeps back is not proposed in any state of the queue
- Only accounts that `queue switch` takes are said to be possible by name
- The background job stores what it sees and leaves itself alone; `switch-at` leaves no job when it ends at once
- `undo` keeps an order that a change never reached, finds the report of the end after a reset, and does not count a limit that was there already
- A question, a line and a yes count for what they were about: also from version 0.8.0, after another limit, and by the distance of two resets
- Limits that have ended are not shown

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-limits`: seven requirements
- `account-queue`: what is shown of a paused queue without its job
- `switch-proposal`: cswap's own choice after a rate limit
- `switch-at`: no job after a switch at once

## Impact

- Affected specs: `account-limits`, `account-queue`, `switch-proposal`, `switch-at`
- Affected code: `Sources/CswapCore/Queue*.swift`, `SwitchAtQueue`, `AccountLimits`, `AccountNames`, `EndReports`, `Hooks`; the skill
