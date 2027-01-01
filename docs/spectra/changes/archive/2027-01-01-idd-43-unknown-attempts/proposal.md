## Why

Three small points. A `cswap switch` that never ends in time was run 7 or 8 times an hour by `switch-at`, and each of these can have worked (#43). A queue said "changed by hand" when `switch-at` had switched (#43). A proposal did not say that the plans were not compared when cswap was too slow (#45).

## What Changes

- `switch-at` ends after three attempts within an hour of which nobody knows the result, in a terminal and in the background
- The pause of a queue names `switch-at` when that has switched
- A proposal says when the plans could not be compared

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `switch-at`: how often an attempt with an unknown result is repeated
- `account-queue`: what the pause says after a switch of `switch-at`
- `switch-proposal`: what is said when the accounts cannot be read

## Impact

- Affected specs: switch-at, account-queue, switch-proposal
- Affected code:
  - Modified: Sources/CswapCore/SwitchAt.swift, Sources/CswapCore/QueueSwitch.swift, Sources/CswapCore/QueueStore.swift, Sources/CswapCore/QueueLook.swift, Sources/CswapCore/QueueText.swift, Sources/CswapCore/SmallPlan.swift, Sources/CswapCore/SwitchAtUsage.swift, Sources/CswapCore/QueueAskHook.swift, Sources/CswapCore/QueueCommand.swift, Sources/CswapCore/QueueUndo.swift
