## 1. Core

- [x] 1.1 `SwitchPlan` and its command line, so that "A plan is an ordered list of accounts with leave conditions" holds, following "Each --at belongs to the --account before it" and "--background needs --until". Verify: `SwitchPlanOptionsTests` passes.
- [x] 1.2 `PlanDecision` and `PlanProgress`, following "Decision logic is a pure function"; they cover "The next account is the first unused one below its limit", "A plan ends in one of four ways" and "Only readings decide". Verify: `PlanDecisionTests` passes.
- [x] 1.3 [after: 1.1, 1.2] The run, following "An attempt is stored before the switch" and "The end is stored before the LaunchAgent is removed"; it covers "Progress survives a restart and a crash", "A failed switch does not end a plan" and "A dry run shows the full plan". Verify: `SwitchPlanRunTests` passes without real sleeping.
- [x] 1.4 [after: 1.1] `SwitchAgent` registers a plan with the LaunchAgent of a single switch, following "A plan is a form of switch-at, not a new subcommand"; it covers "Only one can be registered" and "The status shows every account of a plan". Verify: `SwitchAgentTests` passes with a fake `launchctl`.
- [x] 1.5 [after: 1.3, 1.4] `EndReports`, following "Reports are files that a session start takes"; it covers "The end is reported at the next session start" and "SessionStart hands over reports of ended runs". Verify: `SessionContextTests` and `SwitchAgentTests` pass.

## 2. Command line

- [x] 2.1 [after: 1.5] The binary runs a plan with `--dry-run`, `--background` and `--registered`. Verify: `SwitchAtCLITests` runs the built binary with a fake cswap, including one that is killed after its first switch and started again.

## 3. Texts

- [x] 3.1 [after: 2.1] README, CHANGELOG, plugin CLAUDE.md, plugin descriptions, MCP instructions and the `cswap-switch` skill describe plans, so that "The skill drafts a plan and asks once" holds. Verify: content review against the specs.
