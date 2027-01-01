## Why

The check of the new drawing (#41) found cases in which it says more than is true, such as the place that an account will have later, or leaves a fact out, such as the weekly reset of an account at its 5-hour limit.

## What Changes

- An account that comes back before its weekly reset has its present place in front and "at its place" in its line
- The time of coming back counts a 5-hour window that lasts longer than the week
- Accounts that the queue never leaves have no percentage at which they are left
- Resting accounts have their weekly reset and their limit in every case
- A name is not shortened to what a command takes for another account
- The skill names the lines around the drawing that the user needs

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-queue`: the drawing and the skill
- `account-limits`: the limit of an account that rests

## Impact

- Affected specs: account-queue, account-limits
- Affected code:
  - Modified: Sources/CswapCore/QueueDrawing.swift, Sources/CswapCore/QueueText.swift, Sources/CswapCore/Queue.swift, Sources/CswapCore/QueueTools.swift, Sources/CswapCore/QueueCommand.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md, README.md, CHANGELOG.md
