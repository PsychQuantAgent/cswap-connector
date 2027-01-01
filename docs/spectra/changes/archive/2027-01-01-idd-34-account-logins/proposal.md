## Why

The login that cswap has stored for an account can expire. A switch to it stops every open session, and a queue waited for hours without saying why (#34).

## What Changes

- The accounts block, `cswap_usage`, the queue and `switch-at` say that an account has to be signed in again, or that its login ends within 3 days
- The queue passes over such an account, which keeps its place, and reminds the user at breaks
- The skill reads the login state before it proposes or switches

## Capabilities

### New Capabilities

- `account-login`: what is said about the login of an account, and when

### Modified Capabilities

- `account-queue`: such an account rests in the drawing
- `switch-at`: the reason for waiting

## Impact

- Affected specs: account-login, account-queue, switch-at
- Affected code:
  - New: Sources/CswapCore/Login.swift, Tests/CswapCoreTests/LoginTests.swift
  - Modified: Sources/CswapCore/Models.swift, Sources/CswapCore/Queue.swift, Sources/CswapCore/QueueLook.swift, Sources/CswapCore/QueueAskHook.swift, Sources/CswapCore/QueueReasons.swift, Sources/CswapCore/QueueSwitch.swift, Sources/CswapCore/QueueDrawing.swift, Sources/CswapCore/SwitchDecision.swift, Sources/CswapCore/SwitchAt.swift, Sources/CswapCore/AccountsBlock.swift, Sources/CswapCore/Tools.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md, README.md, CHANGELOG.md
