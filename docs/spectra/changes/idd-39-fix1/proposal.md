## Why

The first check of the corrections for #39 found that an unrelated change could delete a skip while cswap reported a wrong reset, and six smaller cases.

## What Changes

- Limits that have ended stay in the file; they are only left out of comparisons and texts
- `switch-at` that ends without a switch leaves the last change as it is
- cswap's own choice is not proposed when it cannot be known whether the user keeps that account back

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `account-limits`: the skip, `undo`, and what is proposed after a rate limit

## Impact

- Affected specs: `account-limits`
- Affected code: `QueueCommand`, `QueueChange`, `QueueAskHook`, `SwitchAtQueue`, `EndReports`, `AccountLimits`, `Queue`
