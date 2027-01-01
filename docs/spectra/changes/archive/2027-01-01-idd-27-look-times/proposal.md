## Why

The time between two checks did not depend on how near the account in use is to the percentage at which something happens (#27), and a check in the background gave up after 5 seconds on a busy Mac (#28).

## What Changes

- 10 minutes, 2 minutes from 15 points, 1 minute from 5 points, for the hooks, the looks in the background and `switch-at` without `--interval`
- A read that no one waits for has 30 seconds, and a look in the background reads without the lock

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-queue`: when cswap is read, and without the lock
- `switch-at`: the time between two reads
- `cswap-reader`: 30 seconds in the background

## Impact

- Affected specs: account-queue, switch-at, cswap-reader
- Affected code:
  - New: Sources/CswapCore/LookTimes.swift, Tests/CswapCoreTests/LookTimesTests.swift
  - Modified: Sources/CswapCore/QueueLook.swift, Sources/CswapCore/QueueAskHook.swift, Sources/CswapCore/QueueSwitch.swift, Sources/CswapCore/QueueAgent.swift, Sources/CswapCore/Reader.swift, Sources/CswapCore/SwitchAt.swift, Sources/CswapCore/SwitchAtOptions.swift, Sources/CswapCore/SwitchAtQueue.swift, Sources/CswapCore/SwitchAtUsage.swift, README.md, CHANGELOG.md, plugins/cswap-connector/skills/cswap-switch/SKILL.md, plugins/cswap-connector/CLAUDE.md
