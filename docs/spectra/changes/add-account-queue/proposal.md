## Why

A plan uses each account once and then ends. The weekly quota of every account comes back, so the user has to agree to a new plan again and again. The accounts form a queue that goes round (#23). Switching is not free either: after a switch, every open session sends its whole conversation again. So the queue stays with an account and asks before it leaves it.

## What Changes

- New `queue` command and one file, `~/.claude/.cswap/queue.json`: the order, the rules, the account in use, known resets, and whether the queue is paused and why.
- New `Stop` hook. At a break in the work it shows the user one line: which account comes next, what is left there, when that expires, and how many other sessions are working. It never switches and never makes Claude go on.
- `queue switch <account>` carries out a switch that the user agreed to. It keeps the limits on frequent switching and writes one line to `history.jsonl`.
- Only a queue that the user set to go on without an answer has something in the background: launchd starts a short look every 2 minutes. No process stays.
- Two MCP tools: `cswap_queue` shows the queue, `cswap_queue_change` does everything that the command does, with the same code and the same lock. Neither switches an account. Letting the queue go on without an answer, and any change that lets such a queue do more, needs the user's yes in a dialog of Claude Code.
- Accounts are told apart by email address and organization, because two accounts can have one email address. The user names one by number, alias or email address, and a switch runs `cswap switch <number>`.
- `switch-at --from A --to B --at N` keeps its options and exit codes. In the background it becomes a queue of two accounts that goes round once.
- **BREAKING** Plans (`switch-at --account …`, `--rules`, `--after-reset`, `--replace`) are removed. The rules that the user recorded with `plan-rules` stay, and Claude reads them before it proposes a queue. A plan is now `queue set <accounts> --once`. A plan or switch that 0.7.0 registered runs to its end, and `--status` and `--cancel` still reach it.

## Capabilities

### New Capabilities

- `account-queue`: the order, the reasons to ask, the question at a break, the switch after an answer, going on without an answer, and the file
- `account-identity`: which account is meant, how it is named and shown, and the check after a switch

### Modified Capabilities

- `switch-at`: runs as a queue that goes round once
- `switch-plan`: removed, replaced by the queue
- `switch-proposal`: the skill agrees on a queue instead of a plan, and a rate limit names the next account of the queue
- `session-usage-context`: a new session gets the state of the queue instead of a question about a plan
- `usage-mcp-tools`: four tools instead of two
- `switch-notice`, `usage-estimate`, `program-install`, `plan-rules`: what they said about plans now holds for the queue

## Impact

- Affected specs: `account-queue`, `account-identity`, `switch-at`, `switch-plan`, `switch-proposal`, `session-usage-context`, `usage-mcp-tools`, `switch-notice`, `usage-estimate`, `program-install`, `plan-rules`
- Affected code: new `Sources/CswapCore/Queue*.swift` and `AccountNames.swift`; removed `SwitchPlan`, `PlanDecision`, `PlanProgress`, `SwitchPlanRun`, `PlanQuestion`, `PlanProposal`, `PlanOutlook`, `SwitchAgent`, `AgentJob` and their tests; smaller `SwitchAt`, `SwitchAtOptions`; the wrapper, `hooks.json`, the skill, README, CLAUDE.md, CHANGELOG
- New files on the user's Mac: `~/.claude/.cswap/`, and one LaunchAgent only while the queue goes on without an answer
