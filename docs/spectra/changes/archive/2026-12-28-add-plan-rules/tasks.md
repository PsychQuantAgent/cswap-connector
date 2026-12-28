## 1. Rules

- [x] 1.1 `LeaveCondition`, `PlanRules` and `AfterReset` with their options, following "A condition of the user's own replaces the rule set" and "The rule set is not stored"; they cover "Each account has a leave condition" and "Named rule sets". Verify: `SwitchPlanOptionsTests` passes.
- [x] 1.2 [after: 1.1] Stored resets in `PlanProgress`, following "The reset is the one stored while it was ahead" and "A target is full from 99% in both rule sets"; they cover "An account is left at its own reset" and "The user chooses what a reset before the turn does". Verify: `PlanRoutesTests` has a test for each route R1 to R10, for both rule sets.

## 2. Proposal and question

- [x] 2.1 [after: 1.2] `PlanOutlook` and `PlanProposal`, following "The outlook takes the slowest case"; they cover "A dry run shows what the user needs to decide". Verify: `PlanProposalTests` passes.
- [x] 2.2 [after: 2.1] `PlanQuestion`, following "A question is a file, and the plan goes on"; it covers "A better order is only asked about", "SessionStart hands over a question" and "A prompt hands over a question". Verify: `PlanQuestionTests` passes.
- [x] 2.3 [after: 1.2] `--replace`, following "Replacing stops the old plan first"; it covers "An agreed plan replaces the running one in one step". Verify: `PlanReplaceTests` passes with a fake `launchctl`.

## 3. The user's own rules

- [x] 3.1 [after: 1.1] `plan-rules`, following "Recorded rules are notes"; it covers "Rules are recorded in the user's words" and "A recorded rule is never agreement". Verify: `RecordedRulesTests` and `WrapperInstallTests` pass.

## 4. Texts

- [x] 4.1 [after: 2.3, 3.1] The skill, README, CHANGELOG, plugin CLAUDE.md and help text, following "The conversation is written into the skill"; they cover "The skill agrees on a plan with the user". Verify: content review against the specs.
