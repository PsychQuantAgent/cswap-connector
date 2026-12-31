## Why

The first review of the account queue (#23) found cases in which an account could be switched although the user had not agreed to it, or in which the limits on frequent switching did not hold: a yes that was used for another change than the one shown, an account list from before a switch, a switch that took effect late, and a program that was stopped in between. The rule above all others is that no switch happens that the user did not agree to.

## What Changes

- **Consent**: a yes in the dialog counts only for exactly that change and for the queue as it was. An account that was found once is kept by its identity. When the numbers in cswap have changed, a number is refused until the queue was shown again.
- **Old readings**: a list that was read before the queue changed is not used. A registration and a look that searched the logs read again before they switch. Without an active account nothing is switched.
- **Count of switches**: the 3 minutes begin when the switch was seen. A switch that may have worked counts too. `queue resume` and `queue stop` do not forget switches. `switch-at` in a terminal waits for the 3 minutes and writes its switch to the history. One switch gives one line and one notice, also after a crash.
- **Pauses**: a change after a switch that has failed is one by hand. An account in use that is not in the queue pauses it.
- **Resets and questions**: missed weeks count by the last reset of each account, and a question that is due needs no further read.
- **Percentages**: the queue leaves an account at 98% instead of 99%, and asks at 80%, 95% and 98%. An account that would be left again at once is not taken, and not shown as the next one.
- **launchd**: the job of another Claude config folder is never used, changed or removed. A new version keeps the interval of `switch-at`.
- **Input**: numbers of any size, `null`, options given twice, stored values out of range, and control characters in names are handled.
- One test runs random sequences of all of this and checks the rules after each step.
- Some requirements now say what the program did already, such as that a question about quota that expires offers that account.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `account-queue`: the percentages at which it asks and leaves, old readings, the count of switches, late and failed switches, missed resets, other config folders, damaged values
- `account-identity`: numbers that have changed, a row without an organization, an old file that was unclear once
- `switch-at`: 3 minutes to the last switch, the history, the second read at the registration, the interval, options given twice
- `usage-mcp-tools`: what a yes counts for, wrong input, the last switches in the JSON
- `switch-proposal`: what the text after a rate limit promises, the time of the hook, a test for the text of the skill
- `cswap-reader`: `cswap switch` with a number, texts on one line

## Impact

- Affected specs: `account-queue`, `account-identity`, `switch-at`, `usage-mcp-tools`, `switch-proposal`, `cswap-reader`
- Affected code: `Queue*.swift`, `AccountNames.swift`, `AccountSwitcher.swift`, `SwitchAt*.swift`, `EndReports.swift`, `Reader.swift`, `StopFailureHook.swift`, `UsageTracker.swift`, `LeaveRule.swift`, the new `CleanText.swift`, the skill, README, CLAUDE.md, CHANGELOG
- No released version has written a `queue.json`, so nothing has to be taken over
