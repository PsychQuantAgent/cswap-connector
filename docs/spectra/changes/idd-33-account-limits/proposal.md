## Why

Accounts differ in how much of them may be used (#33). Some have a limit that rises as the weekly reset comes closer, some may be used up, and the others keep a small rest. The queue has one percentage for all accounts and all times. Three standard operations are missing too: to leave an account out for one round, to set its limit, and to take back the last change.

## What Changes

- An account can have a limit of its own for its 7-day window, in three steps that count back from its weekly reset: usually, in the last 24 hours, and in the last hour. For good, or for this week only.
- The limit takes the place of the percentage at which the queue leaves an account. It decides when the queue asks about this account, when a queue that goes on leaves it, and whether it is offered. When it rises, the account is offered again.
- `queue limit`, `queue skip` and `queue undo`, and the same three as actions of `cswap_queue_change`. None of them switches an account.
- The limits are in a file of their own, `limits.json`, and stay when the queue ends.
- The view, the questions and the dialog show the limit.
- A session that is still open with 0.8.0 pauses a queue with limits, because it does not know them.

## Capabilities

### New Capabilities

- `account-limits`: how far each account may be used, the skip for one round, and taking back the last change

### Modified Capabilities

- `usage-mcp-tools`: three more actions of `cswap_queue_change`

## Impact

- Affected specs: `account-limits`, `usage-mcp-tools`
- Affected code: new `Sources/CswapCore/AccountLimits.swift` and `QueueUndo.swift`; `LeaveRule`, `Queue*.swift`, `SwitchDecision`, `SwitchAt`; the skill, README, CHANGELOG
- New file on the user's Mac: `~/.claude/.cswap/limits.json`, only after the first change of the queue or of a limit
