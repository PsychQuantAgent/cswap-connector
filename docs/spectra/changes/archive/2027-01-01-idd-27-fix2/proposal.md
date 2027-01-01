## Why

The second round of the joint review of #27 and #28 found two small points in the looks in the background.

## What Changes

- A list that is older than what is stored is not used: a look that is still due reads again, so that a reading of someone else neither keeps a switch away nor is written over
- A `switch-at` in the background does not end because of a list from before
- A switch that is due when `switch-at --background` registers it is read with 5 seconds again, because the user waits for it

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-queue`: which list a look in the background goes by
- `cswap-reader`: which reads have 30 seconds, also for `switch-at` in a terminal

## Impact

- Affected specs: account-queue, cswap-reader
- Affected code:
  - Modified: Sources/CswapCore/QueueSwitch.swift, Sources/CswapCore/SwitchAtQueue.swift
