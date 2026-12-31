## Why

The second check for #39 found four small cases, and one sentence that said more than the code does: a limit of 100% keeps no account back.

## What Changes

- `undo` of a skip holds also while cswap reports a wrong reset
- A lost account whose limit has ended is not one of those to choose from
- After a rate limit without the account list, the lasting limit counts too, and a skip that has ended stays ended

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-limits`: which limit counts when the accounts cannot be read

## Impact

- Affected specs: `account-limits`
- Affected code: `QueueCommand`, `QueueChange`, `QueueAskHook`
