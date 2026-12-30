## Why

A plan (#13) leaves an account when it is full, but not when it resets, so the quota of the next account can expire while the first one is used on. The user also has rules of their own, and no way to see what a plan does in each case before agreeing to it. Requirement: PsychQuantAgent/cswap-connector#16.

## What Changes

- An account without a condition of its own is left at its own weekly reset at the latest.
- Two named rule sets: use what expires first (default) and use everything up.
- The user chooses for each account what happens if it resets before its turn.
- `--dry-run` shows the open questions, what the order can lose, a better order, and the result of each route R1 to R10.
- While a plan runs, the watcher stores a question when a reset makes another order better. A hook hands it to Claude once. The plan itself does not change.
- An agreed new plan replaces the running one in one step.
- `plan-rules` keeps the user's own rules as notes for later proposals.
- The skill is built around the conversation with the user, following Foresay.

## Capabilities

### New Capabilities

- `plan-rules`: recording, listing and removing the user's own rules.

### Modified Capabilities

- `switch-plan`: leave at the reset, rule sets, resets before the turn, the dry run, questions, replacement.
- `switch-proposal`: how the skill agrees on a plan with the user; a prompt hands over a question.
- `session-usage-context`: a session start hands over a question.

## Impact

- Affected code: Sources/CswapCore (new PlanOutlook.swift, PlanProposal.swift, PlanQuestion.swift, RecordedRules.swift; changed SwitchPlan.swift, SwitchAtOptions.swift, PlanDecision.swift, PlanProgress.swift, SwitchPlanRun.swift, SwitchAgent.swift, EndReports.swift, Hooks.swift, SwitchAt.swift), Sources/cswap-connector/main.swift, the wrapper script.
- Affected texts: README.md, CHANGELOG.md, plugins/cswap-connector/CLAUDE.md, the cswap-switch skill.
- The stored progress of a plan has new fields. Plans have not been released, so no old file exists.
- Users get it only with a version bump and a matching release, which is a separate step.
