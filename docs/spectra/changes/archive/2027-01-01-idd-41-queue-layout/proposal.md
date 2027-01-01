## Why

`queue show` lists the accounts with all their facts in one line each. Who is in use, who waits and who cannot be used now looks the same, so it does not look like a queue (#41).

## What Changes

- The queue is drawn as a line of accounts: in use, waiting, and below it those that rest
- Each account that can be used has a bar with the point where it is left, and below it what changes later
- An account that rests has the reason, and when and at which place it comes back
- The skill shows this drawing and makes no table of it
- The JSON of `cswap_queue` stays as it is

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-queue`: how the queue is shown
- `account-limits`: where a limit stands in what is shown

## Impact

- Affected specs: account-queue, account-limits
- Affected code:
  - New: Sources/CswapCore/QueueDrawing.swift, Tests/CswapCoreTests/QueueDrawingTests.swift
  - Modified: Sources/CswapCore/QueueText.swift, Sources/CswapCore/Queue.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md, README.md, CHANGELOG.md
