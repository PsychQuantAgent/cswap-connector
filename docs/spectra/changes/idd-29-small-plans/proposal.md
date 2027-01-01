## Why

An account with a small plan is soon used up, so a switch to it leads to the next switch, and each one makes every open session send its whole conversation again (#29).

## What Changes

- After a rate limit and in `cswap_switch_preview`, an account with the plan Pro, Team or Free is not proposed while one with a larger plan can be used
- When only small ones are left, they are proposed, and the text says so
- The skill leaves such accounts out of the queue that it suggests

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `switch-proposal`: which account is proposed
- `usage-mcp-tools`: `cswap_switch_preview`

## Impact

- Affected specs: switch-proposal, usage-mcp-tools
- Affected code:
  - New: Sources/CswapCore/SmallPlan.swift, Tests/CswapCoreTests/SmallPlanTests.swift
  - Modified: Sources/CswapCore/Hooks.swift, Sources/CswapCore/QueueAskHook.swift, Sources/CswapCore/Tools.swift, Sources/cswap-connector/MCPServer.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md, README.md, CHANGELOG.md
