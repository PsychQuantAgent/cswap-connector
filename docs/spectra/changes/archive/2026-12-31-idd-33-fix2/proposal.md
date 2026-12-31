## Why

The second check of #33 found that an account could go beyond its own limit without a word when no other one was free, and some cases that the first corrections had missed.

## What Changes

- The user hears once when the account in use is at its own limit and no other account is offered. After a rate limit, no account is proposed that the user keeps back.
- `undo` brings nothing back from before a `switch-at`.
- A background job of a version without limits is replaced as soon as a limit counts for it.
- Limits are shown after a queue has ended too.
- Two older requirements about the last hour, and the one about cswap's own proposal, name the limits.

## Capabilities

### Modified Capabilities

- `account-limits`, `account-queue`, `switch-proposal`: the above

## Impact

- Affected specs: `account-limits`, `account-queue`, `switch-proposal`
- Affected code: `Queue*`, `Hooks`, `SwitchAtQueue`, `EndReports`, README, CHANGELOG
