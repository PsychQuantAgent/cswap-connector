## Why

The reviews of #23, #33 and #39 found weak points in older code: races between hooks, switches with an unknown result that did not count, and a line that said "failed" about a switch that had worked (#30).

## What Changes

- A prompt right before the message to a stopped session keeps the message away
- Of several hooks at the same moment, one shows a notification or a hint
- Every switch with an unknown result has its own line and counts for the pause after three switches
- A switch that cswap has reported is not called failed when the accounts cannot be read after it
- An override that cannot be started leads to exit code 7
- What is accepted is in the specs: an error of another account with the same reset, the token in the process of the hook, the first 4,000 characters, a limit without an organization

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `switch-at`: attempts, the end, the wrapper
- `account-queue`: what counts, and what is asked after a switch
- `switch-notice`: the last moment before a message
- `switch-proposal`: hooks at the same moment
- `account-limits`: a limit without an organization

## Impact

- Affected specs: switch-at, account-queue, switch-notice, switch-proposal, account-limits
- Affected code:
  - Modified: Sources/CswapCore/StoppedSession.swift, Sources/CswapCore/SwitchNoticeHook.swift, Sources/CswapCore/FileLock.swift, Sources/CswapCore/Hooks.swift, Sources/CswapCore/QueueAskHook.swift, Sources/CswapCore/QueueLook.swift, Sources/CswapCore/QueueSwitch.swift, Sources/CswapCore/QueueText.swift, Sources/CswapCore/SwitchAt.swift, plugins/cswap-connector/bin/cswap-connector-wrapper.sh, CHANGELOG.md
