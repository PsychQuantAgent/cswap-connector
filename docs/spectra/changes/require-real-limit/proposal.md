## Why

A plan leaves an account at 100% as soon as cswap reports 100%. That percentage is rounded, so quota can be left when the plan switches. For the user, 100% means that the limit was reached, not the percentage that is shown. Requirement: PsychQuantAgent/cswap-connector#19.

## What Changes

- Where the limit of the account in use is 100%, the plan leaves it only when cswap reports at least 99% and Claude Code logged the error of a request that this account's 5-hour or weekly limit stopped.
- `--at` also accepts 100, for a single switch and for one account of a plan, with the same meaning.
- An account at 99% or more is never switched to, also with a higher `--at`.
- The watcher reads the session logs for such errors, only while one could decide.
- The dry run, the status, the help text and the skill explain 100% in this sense and say that at least one request fails before such a switch.
- Nothing changes at 99%, at a given usage up to 99.9 or a time, at the reset, and at the end time.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `switch-plan`: when 100% counts as reached.
- `switch-at`: `--at 100`, and when a target is full.
- `switch-proposal`: how the skill explains 100%.

## Impact

- Affected code: Sources/CswapCore (new LimitErrors.swift; changed PlanDecision.swift, PlanProgress.swift, PlanProposal.swift, PlanQuestion.swift, SessionLogReader.swift, AgentJob.swift, SwitchAgent.swift, SwitchAt.swift, SwitchAtOptions.swift, SwitchDecision.swift, SwitchPlan.swift, SwitchPlanRun.swift), Sources/cswap-connector/main.swift.
- Affected texts: README.md, CHANGELOG.md, plugins/cswap-connector/CLAUDE.md, the cswap-switch skill.
- The stored progress of a plan has two new optional fields. Files of 0.5.0 can still be read.
- Users get it only with a version bump and a matching release, which is a separate step.
