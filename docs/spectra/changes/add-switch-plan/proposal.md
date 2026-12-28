## Why

`switch-at` carries out one switch and ends. Using up several accounts before their weekly resets needs a new command and a new confirmation for every switch. Requirement: PsychQuantAgent/cswap-connector#13.

## What Changes

- `switch-at` accepts a plan: `--account <email> [--at <pct> | --at <time>]`, two or more times, in order. It is confirmed once and run by the LaunchAgent that a single switch uses.
- The plan stores its progress, so it continues after a restart or a crash without repeating a switch.
- `--dry-run` prints the full plan and what would happen now. `--status` shows the current step and the state of every account.
- When a registered switch or plan has ended, the next session start reports it once.
- The `cswap-switch` skill drafts a plan, shows it as a table and registers it after one confirmation.

## Capabilities

### New Capabilities

- `switch-plan`: several switches the user agreed to at once: the plan, how the next account is chosen, how it ends, and what is stored.

### Modified Capabilities

- `switch-at`: only one switch or plan can be registered, and its end is reported.
- `session-usage-context`: the session start also hands over the report.
- `switch-proposal`: the skill may order accounts in the draft of a plan.

## Impact

- Affected code: Sources/CswapCore (new SwitchPlan.swift, PlanDecision.swift, PlanProgress.swift, SwitchPlanRun.swift, AgentJob.swift, EndReports.swift; changed SwitchAt.swift, SwitchAtOptions.swift, SwitchAgent.swift, Hooks.swift), Sources/cswap-connector/main.swift.
- Affected texts: README.md, CHANGELOG.md, plugins/cswap-connector/CLAUDE.md, the cswap-switch skill, the plugin descriptions, the MCP instructions.
- `add-switch-at` is finished but not archived. Archive it before this change, because this change modifies its specs.
- Users get it only with a version bump and a matching release, which is a separate step.
