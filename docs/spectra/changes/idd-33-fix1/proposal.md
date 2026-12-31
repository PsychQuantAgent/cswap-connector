## Why

The first check of the limits of single accounts (#33) found 25 cases to correct. The two that matter most could make a switch that the user had cancelled.

## What Changes

- `undo` never brings a `switch-at` back, notices changes by an older version, and keeps what it is not about.
- A `switch-at` with a limit can be cancelled by an older version, and without a readable `limits.json`.
- An older version does not keep other sessions from asking about a queue with limits.
- `stop` and `pause` do not depend on what `undo` needs, and `stop` with a broken file ends the queue first.
- After a queue has ended, limits are set by what cswap reports now. A limit for this week and a skip need a reset that cswap reports.
- The dialog names the account and the limit that change.
- An open question ends when its account may not be offered any more.

## Capabilities

### Modified Capabilities

- `account-limits`: all of the above

## Impact

- Affected specs: `account-limits`
- Affected code: `AccountLimits`, `Queue*`, `SwitchAt`, `SwitchAtQueue`, the wrapper, the skill, README
- New file on the user's Mac: `~/.claude/.cswap/next-look-2`, in place of `next-look` for a queue with limits
