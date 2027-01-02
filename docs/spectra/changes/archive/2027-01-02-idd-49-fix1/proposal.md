## Why

A review of the fixes for #49 found a reminder that was lost in the last hour before a weekly reset. And #49 says that a failed switch is told to the user, but only `queue show` said it.

## What Changes

- A switch at the limit that has failed more than once is told once, until a switch has worked
- In the last hour before the weekly reset, a reminder above the default limit comes, because the account may be used up then
- Usage that is not known while a reminder is changed does not make it come again

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `account-reminders`: the fifth case that is told without a reminder, and when a percentage counts as reached together with the limit

## Impact

- Affected specs: account-reminders
- Affected code: Sources/CswapCore/QueueReasons.swift, RetryWait.swift, QueueChange.swift, QueueText.swift
