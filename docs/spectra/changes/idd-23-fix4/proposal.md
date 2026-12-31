## Why

The third review of the account queue (#23) found that the time limit for a started switch is too coarse. After a sleep of the Mac or two slow reads, the queue took its own switch for one by hand and paused, although cswap had reported it as done (#35). It also found texts that say more than is known: that a question was shown after the last answer, that a paused queue will switch by itself after a new order, and a proposal that a message of an agent could use up (#36).

## What Changes

- **One rule for a late result**: a switch that cswap reported, or whose target was seen in use, is the program's own at any age. Only one of which nobody knows the result is its own for 10 minutes. The queue, the registered `switch-at` and the one in a terminal use the same rule.
- **The history says what is known**: the line of a switch is stored before cswap is called, and cswap's answer before the list is read. When the start cannot be stored, nothing is switched.
- **Texts after a switch**: going back by hand after a switch reads "from b to a". A late change of which nobody saw the result is not called one by hand. The end report of `switch-at` says that a switch was tried and that its result is not known.
- **`switch-at` in a terminal** completes its line when it sees the target in use, and says so when it cannot.
- **The text for an answer** says when the question was shown, and that a yes to something that Claude asked later does not count.
- **A late yes** in the dialog gets the same text from both kinds of client.
- **A paused queue**: the texts about a new order promise neither a dialog nor a switch.
- **The proposal after a rate limit** waits for a prompt of the user, says whose words count, and is dropped when Claude Code goes on after the reset.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `account-queue`: whose switch a late change is, the start in the history, the time in the text for an answer, a new order for a paused queue
- `switch-at`: the result in the history, a change by hand after the switch, the end report
- `switch-proposal`: which prompt gets the proposal
- `session-usage-context`: a paused queue with a new order
- `usage-mcp-tools`: the text for a late yes

## Impact

- Affected specs: `account-queue`, `switch-at`, `switch-proposal`, `session-usage-context`, `usage-mcp-tools`
- Affected code: `Queue*.swift`, `AccountSwitcher.swift`, `SwitchAt*.swift`, `Hooks.swift`, `MCPServer.swift`, the skill, README, CLAUDE.md, CHANGELOG
- `switch-at` in a terminal now ends with exit code 4 when someone goes back by hand after its switch
