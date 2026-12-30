## Why

A user can want to agree to one switch in advance: when the active account reaches a given usage, move to one named account. Nothing does this today. cswap-connector only proposes switches. `cswap auto` acts at a threshold, but it chooses the target itself and keeps switching afterwards. Requirement: PsychQuantAgent/cswap-connector#11.

## What Changes

- Add a subcommand, `cswap-connector switch-at --from <email> --to <email> --at <pct> [--until <time>] [--interval <seconds>] [--dry-run]`. It polls `cswap list --json`, switches to `<to>` at the threshold, and ends with an outcome line and an exit code of its own once the switch has succeeded.
- Add `--background`, which keeps it running outside the terminal or session as a one-shot LaunchAgent, with `--status` and `--cancel`.
- Allow `cswap switch` in one component, `AccountSwitcher`, used only by `switch-at`. The reader, the hooks and the MCP server stay read-only.
- Make the plugin's wrapper script report a failure for `switch-at` instead of exiting 0 silently, as it does for hooks.
- Teach the `cswap-switch` skill when Claude is allowed to start `switch-at` and how to report its result.

## Capabilities

### New Capabilities

- `switch-at`: the one switch the user set up in advance: its arguments, when it switches, when it stops without switching, and how it reports the outcome.

### Modified Capabilities

- `cswap-reader`: the rule that the plugin never invokes `cswap switch` now has one exception, `AccountSwitcher`.
- `switch-proposal`: the skill also covers a switch the user set up in advance.

## Impact

- Affected code: Sources/CswapCore (new SwitchAtOptions.swift, SwitchDecision.swift, SwitchAt.swift, AccountSwitcher.swift, SwitchAgent.swift), Sources/cswap-connector/main.swift, Sources/cswap-connector/MCPServer.swift (instructions text), plugins/cswap-connector/bin/cswap-connector-wrapper.sh.
- Affected texts: README.md, plugins/cswap-connector/CLAUDE.md, the cswap-switch skill, and the plugin descriptions.
- `add-cswap-usage-connector` is finished but not archived. Archive it before this change, because this change modifies two of its specs.
- Users get the subcommand only with a version bump and a matching release, which is a separate step.
