## Why

The joint review of #34, #32, #27, #28, #30, #26 and #3 found that readings of others kept a due switch away, and smaller points.

## What Changes

- A look in the background goes by its own last look when the account is to be left
- The limit of an account for its last hour counts for the times, also in a queue that only asks
- Every read of a background look has 30 seconds
- A login reminder is not repeated after a failed reading, and comes at once for a new case
- Extra reads after a failed switch and after a failed read are gone
- The pause after three switches says how often cswap was told to switch
- A hook waits at most 1 second for the file of a stopped session

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-queue`: times of the looks, the pause
- `account-login`: when the reminder comes again
- `cswap-reader`: 30 seconds also after a switch
- `switch-at`: the shell of the wrapper
- `switch-notice`: how long a hook waits

## Impact

- Affected specs: account-queue, account-login, cswap-reader, switch-at, switch-notice
- Affected code:
  - Modified: Sources/CswapCore/LookTimes.swift, Sources/CswapCore/Login.swift, Sources/CswapCore/Queue.swift, Sources/CswapCore/QueueLook.swift, Sources/CswapCore/QueueSwitch.swift, Sources/CswapCore/QueueAskHook.swift, Sources/CswapCore/StoppedSession.swift, Sources/CswapCore/SwitchNoticeHook.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md
