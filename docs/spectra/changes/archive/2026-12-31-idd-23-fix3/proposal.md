## Why

The second review of the account queue (#23) found cases in which an account could still be switched against the user's last decision, in which a switch was forgotten that counts against frequent switching, and in which a text led Claude past the dialog. It also found that the queue asked at the next break to go back to the account that the user had just left.

## What Changes

- **`switch-at` in a terminal** decides again from a new list right before it switches. It writes the start of its switch to the history before it calls cswap, so a switch with an unknown result counts, also after Ctrl-C.
- **Old registrations**: a job of 0.7.0 whose file is gone is found, shown and ended. Nothing says that nothing is registered while launchd has not confirmed it.
- **Forgotten and late switches**: a switch that was tried before launchd refused a registration stays in the history. A switch that was started explains a change of the account for 10 minutes only.
- **No question to go back**: the points before the reset of the account that was left count as asked when they have passed.
- **Consent**: for a queue that goes on without an answer, the texts after a pause and about a new order name the tool that asks in the dialog, and say that the queue then switches by itself. The text for an answer waits for a prompt of the user.
- **Reads**: the hooks read cswap at most once in 10 minutes also while it fails. After a switch with an unknown result, the next look is due at once. A read that fails after a yes is tried once more.
- **Texts and states**: `registered:` only when it is stored, the real reason in the end report, the percentage in the text about going on, new numbers stored after a refusal, `switch-at` looks names up among those that the queue has shown, and moving an account ends the question about the order.
- A yes counts for one hour. The program did this already for one kind of client.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `account-queue`: the account that was left, the texts for a queue that goes on, prompts of others, reads while cswap fails, open results, a second try after a yes, started switches without a result
- `switch-at`: the second decision with the lock, the start in the history, what stays when a registration fails, old jobs without a file, the reason at the end time
- `account-identity`: new numbers are stored after a refusal, also for `switch-at` and a dry run
- `usage-mcp-tools`: a yes counts for one hour, the percentage in the answer
- `session-usage-context`: a paused queue that goes on

## Impact

- Affected specs: `account-queue`, `switch-at`, `account-identity`, `usage-mcp-tools`, `session-usage-context`
- Affected code: `Queue*.swift`, `SwitchAt*.swift`, `OldRegistration.swift`, `Hooks.swift`, `SwitchNoticeHook.swift`, `MCPServer.swift`, `main.swift`, the skill, README, CLAUDE.md, CHANGELOG
- `launchctl` is now found on `PATH`, like `cswap`, so that a test of the built program can put a fake in front of it
