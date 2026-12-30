## Why

cswap projects when an account runs out from its average use since the week began. Use comes in bursts, so the recent pace matters more, and the percentage moves in steps of 1%, so it shows a change of pace late. Requirement: PsychQuantAgent/cswap-connector#14.

## What Changes

- The connector estimates when the account in use reaches 100%, from the pace of recent use on this Mac.
- It reads time, model and token counts from Claude Code's local session logs, only what was added since the last read, in a background process.
- It records the percentages that cswap reports, and learns from them how much use equals 1%.
- The estimate is shown below the active account at session start and in `cswap_usage`, and in `switch-at --status` while a watcher runs.
- `replay-evaluation`, a development tool, replays past logs and compares ways to estimate the pace.

## Capabilities

### New Capabilities

- `usage-estimate`: how use is counted, how the pace is estimated and calibrated, what is said, and what is stored.

### Modified Capabilities

- `session-usage-context`: the accounts block has a line with the estimate.
- `usage-mcp-tools`: `cswap_usage` shows the same line.
- `switch-at`: the status of a running watcher shows it.

## Impact

- Affected code: Sources/CswapCore (new TokenUnits.swift, SessionLogReader.swift, SessionLogFolder.swift, UsageLog.swift, UsageStore.swift, UsageReadings.swift, UsagePace.swift, UsageCalibration.swift, UsageEstimate.swift, UsageTracker.swift, FileLock.swift, Home.swift; changed Models.swift, Reader.swift, AccountsBlock.swift, Tools.swift, Hooks.swift, SwitchAgent.swift), Sources/cswap-connector, Sources/replay-evaluation (new).
- New dependency: `StatSwiftNonparametricRegression` (MIT), pinned by revision, with its two dependencies.
- Affected texts: README.md, CHANGELOG.md, plugins/cswap-connector/CLAUDE.md, THIRD-PARTY-NOTICES.md (new), the cswap-switch skill.
- Users get it only with a version bump and a matching release, which is a separate step.
