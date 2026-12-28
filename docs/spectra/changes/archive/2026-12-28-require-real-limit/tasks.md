## 1. Limit errors

- [x] 1.1 `LimitErrors` and `SessionLogReader.readLimitErrors`, following "An error belongs to a window with the same reset that shows at least 99%" and "In doubt it stays"; they cover "100% means that the limit was reached". Verify: `LimitErrorTests` has every form of the reset time, also over the turn of the year, and text quoted in a conversation.
- [x] 1.2 [after: 1.1] `LimitErrorSearch`, following "The logs are read only when an error would decide"; it covers "The logs are read only when needed". Verify: `LimitErrorTests` passes, and a look at real logs with a release build uses bounded memory.

## 2. Plan

- [x] 2.1 [after: 1.1] `PlanDecision.state` and the new fields of `PlanProgress`, following "The error reaches the decision through the progress" and "Errors of the first two minutes after a switch do not count". Verify: `PlanLimitTests` passes for both rule sets, and `UsageEstimateTests` still finds no estimate in the deciding files.
- [x] 2.2 [after: 1.2, 2.1] The watcher, `--status` and `--replace`; they cover "The status tells a shown 100% from a reached one". Verify: `PlanLimitTests`, `PlanReplaceTests` and `SwitchAtCLITests` pass.

- [x] 2.3 [after: 2.2] `--at 100` for one switch and in a plan, following "`--at 100` is a usage like any other, met by the same rule", "Without a switch, errors count from the setup on" and "An account at 99% or more is never taken"; they cover "At 100 the limit itself is the threshold". Verify: `SwitchAtTests`, `SwitchDecisionTests`, `SwitchAtOptionsTests`, `SwitchPlanOptionsTests` and `PlanRoutesTests` pass.

## 3. Texts

- [x] 3.1 [after: 2.2] The dry run, following "A proposal does not read the logs". Verify: `PlanProposalTests` and `PlanLimitTests` pass.
- [x] 3.2 [after: 3.1] The help text, skill, README, CHANGELOG and plugin CLAUDE.md; they cover "The skill explains 100% as the limit". Verify: content review against the specs.
