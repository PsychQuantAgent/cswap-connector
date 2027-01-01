## Why

The second review of #29: a model that is used up on both accounts was a reason against the larger one, and the list of reasons was not complete.

## What Changes

- A model that is used up on both accounts is no reason
- The reasons are complete, and the hook reads the accounts once

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `switch-proposal`: the reasons against an account

## Impact

- Affected specs: switch-proposal
- Affected code:
  - Modified: Sources/CswapCore/SmallPlan.swift, Sources/CswapCore/Hooks.swift, Sources/CswapCore/QueueAskHook.swift, Tests/CswapCoreTests/SmallPlanTests.swift
