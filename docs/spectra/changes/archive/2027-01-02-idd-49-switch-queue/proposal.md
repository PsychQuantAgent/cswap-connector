## Why

A queue did not switch by default. It asked at 80%, 95% and 98%, and without an answer the account stayed in use. That it can switch by itself was hidden behind a rule named `goOnWithoutAnswer`. The user set up a queue and expected that it switches (#49). The questions also came below a limit that the user had set (#48).

## What Changes

- **BREAKING**: a queue is a switch queue. At the limit of the account in use it switches to the next one without a question. The mode that waits for an answer is gone, with `--go-on`, `--wait` and `goOnWithoutAnswer`
- **BREAKING**: `--ask-at` and `askAt` are gone, and so are the questions at 80%, 95% and 98%, and those before other quota expires
- A reminder is a tag on an account: at percentages of its week, and before its quota expires unused. It only tells, and changes nothing about the switch. Without a tag nothing is said
- What needs the user is still told without a tag: a login, a pause, the weekly limit without another account, and a new order after an early reset
- A stored queue that waited for answers is paused after the update, and goes on only after the user has agreed in the dialog
- The dialog says what the user agrees to in the first 45 characters of its first line

## Capabilities

### New Capabilities

- `account-reminders`: what a reminder is, when it is told, and how it is set

### Modified Capabilities

- `account-queue`: the queue switches by itself; no questions
- `account-limits`: a limit is where the queue switches, and not where it asks for the last time
- `usage-mcp-tools`: the action `remind`, and `defaultLimit` in place of `rules`
- `switch-proposal`: what is said after a limit while a queue runs, and what the skill says
- `account-identity`, `account-login`, `session-usage-context`, `switch-at`, `usage-estimate`: the same rules in the new words

## Impact

- Affected specs: account-reminders, account-queue, account-limits, usage-mcp-tools, switch-proposal, and the words in account-identity, account-login, session-usage-context, switch-at and usage-estimate
- Affected code: Sources/CswapCore/Queue*.swift, AccountLimits.swift, LookTimes.swift, plugins/cswap-connector/skills/cswap-switch/SKILL.md, README.md
