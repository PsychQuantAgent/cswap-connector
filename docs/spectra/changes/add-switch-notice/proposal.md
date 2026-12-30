## Why

After a switch, running Claude Code sessions go on with the new account, but nobody tells Claude. A session that was stopped by the limit of the account that was left stays stopped until the user writes to it, although it could go on. Requirement: PsychQuantAgent/cswap-connector#21.

## What Changes

- `switch-at` writes one notice after each switch that worked, for one switch and for a plan.
- Working sessions and their agents get the notice after their next tool calls, idle sessions with their next prompt, each once.
- A main session that the weekly or 5-hour limit of the account that was left has stopped gets a message 2 to 7 minutes after the switch that tells it to go on. Only such a session has a waiting process, and only while it is stopped.
- A proposal of cswap from before a switch is dropped, because it proposes to leave the account that was left already.
- The dry run and the skill no longer say that the user has to continue the stopped session.

## Capabilities

### New Capabilities

- `switch-notice`: who is told about a switch, when, and with which text.

### Modified Capabilities

- `switch-plan`: what the dry run says about the session whose request fails at 100%.
- `switch-proposal`: what the skill says about it.

## Impact

- Affected code: Sources/CswapCore (new SwitchNotice.swift, SwitchNoticeHook.swift, StoppedSession.swift; changed Hooks.swift, LimitErrors.swift, PlanDecision.swift, PlanProgress.swift, PlanProposal.swift, PlanQuestion.swift, SwitchAt.swift, SwitchPlanRun.swift), Sources/cswap-connector/main.swift, the wrapper script and hooks.json, which has a new PostToolBatch hook.
- Affected texts: README.md, CHANGELOG.md, plugins/cswap-connector/CLAUDE.md, the cswap-switch skill.
- The stored progress of a plan has two new optional fields. Files of 0.6.0 can still be read.
- Users get it only with a version bump and a matching release, which is a separate step. Sessions that are open during the update need `/reload-plugins`.
