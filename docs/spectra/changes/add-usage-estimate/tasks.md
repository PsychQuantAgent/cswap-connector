## 1. Core

- [x] 1.1 Reader of the session logs, so that "Use is read from the local session logs" and "A request is counted once" hold, following "The unit is the API price", "A request counts once, when it was sent" and "Use is stored per minute for the whole Mac". Verify: `TokenUnitsTests` and `SessionLogTests` pass.
- [x] 1.2 Recorded percentages, so that "Percentages are recorded when cswap is read" holds. Verify: `UsageReadingsTests` passes.
- [x] 1.3 [after: 1.1] Pace, following "Kernel regression without the smallest bandwidths"; it covers "The pace comes from kernel regression". Verify: `UsageEstimateTests` passes and `replay-evaluation` reports the comparison.
- [x] 1.4 [after: 1.2, 1.3] Calibration and outcome, following "Calibration uses changes of the percentage" and "The range is not a promise"; they cover "Units are calibrated per account and window" and "The estimate is a time, a range or a reason". Verify: `UsageEstimateTests` passes.

## 2. Display

- [x] 2.1 [after: 1.4] Show it in the block, `cswap_usage` and the status, following "The logs are read in a process of its own" and "Nothing that decides sees it"; it covers "The block shows the estimate", "cswap_usage shows the estimate", "The status shows the estimate", "Reading the logs does not hold up a session" and "The estimate never decides". Verify: `UsageEstimateTests`, `SwitchAgentTests` and `SwitchAtCLITests` pass.

## 3. Build and texts

- [x] 3.1 The dependency is pinned by revision and its licence notice goes with the plugin and the release. Verify: `make build-universal` puts the notice into `dist`.
- [x] 3.2 [after: 2.1] README, CHANGELOG, plugin CLAUDE.md and the skill describe the estimate and "Only times and numbers are stored". Verify: content review against the specs.
