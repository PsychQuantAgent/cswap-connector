## Why

The second check of the drawing (#41) found a queue that goes round once in which the wrong account is shown as the one that is never left, and some smaller cases.

## What Changes

- Only the only other account of such a queue has no percentage at which it is left
- A skip without a known weekly reset ends at the place of the account
- The 5 hours are named when they give the time of coming back
- A name is not shortened to what looks like a number or a place

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-queue`: the drawing

## Impact

- Affected specs: account-queue
- Affected code:
  - Modified: Sources/CswapCore/QueueDrawing.swift, Sources/CswapCore/QueueText.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md, CHANGELOG.md
