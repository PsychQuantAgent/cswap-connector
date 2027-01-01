## Why

The review of #29 found cases in which the account that is proposed in place of a small one would stop a session again at once, and a sentence that was not true.

## What Changes

- The text names each account with a larger plan and the reason against it
- A window for one model that is full is such a reason, and the percentage of the user's own queue counts
- The preview has one time for both of its reads
- The skill keeps the account in use in the queue, whatever its plan is

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `switch-proposal`: the reasons against an account
- `account-limits`: an exception for small plans
- `usage-mcp-tools`: time and failures of `cswap_switch_preview`

## Impact

- Affected specs: switch-proposal, account-limits, usage-mcp-tools
- Affected code:
  - Modified: Sources/CswapCore/SmallPlan.swift, Sources/CswapCore/Hooks.swift, Sources/CswapCore/QueueAskHook.swift, Sources/CswapCore/Tools.swift, Tests/CswapCoreTests/SmallPlanTests.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md, README.md, CHANGELOG.md
