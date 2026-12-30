## Why

Claude can see how much quota each cswap account has left (`cswap_usage`) and what cswap would do right now (`cswap_switch_preview`), but not the settings behind that answer: the global switch line, one account's own line, and which accounts are held out of rotation. To explain why cswap moves or stays, Claude has to leave the MCP server and run the CLI. Issue: PsychQuantAgent/cswap-connector#3.

## What Changes

- Add a third read-only MCP tool, `cswap_settings`. It returns cswap's `autoswitch.*` settings, each marked as set or default, and each account's own threshold and whether it is disabled.
- Add one read-only cswap invocation, `cswap config list --json`, under the same schema guard, timeout and fail-open messages as the existing two.
- Decode two fields that `cswap list --json` already emits for an account when they are set: `threshold` and `disabled`.
- Narrow the source guard that forbids state-changing cswap calls so that `config list` passes while `config set`, `config unset` and every other state-changing call stay forbidden.
- Update the texts that say the server has two tools or two cswap invocations.

## Non-Goals (optional)

Listed in design.md.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `cswap-reader`: the closed list of allowed cswap invocations grows from two to three; the reader decodes the switch settings and each account's own switch settings.
- `usage-mcp-tools`: the server lists three read-only tools; the new tool's output and its failure behaviour are defined.

## Impact

- Affected specs: `cswap-reader`, `usage-mcp-tools`
- Affected code:
  - Modified: Sources/CswapCore/Reader.swift, Sources/CswapCore/Models.swift, Sources/CswapCore/Tools.swift, Sources/cswap-connector/MCPServer.swift, Sources/CswapCore/AccountsBlock.swift, Sources/cswap-connector/main.swift, Tests/CswapCoreTests/ReaderTests.swift, Tests/CswapCoreTests/MCPTests.swift, README.md, plugins/cswap-connector/CLAUDE.md, plugins/cswap-connector/skills/cswap-switch/SKILL.md
  - New: Sources/CswapCore/Settings.swift, Tests/CswapCoreTests/SettingsTests.swift, Tests/CswapCoreTests/SettingsToolTests.swift, Tests/CswapCoreTests/Fixtures/config_ok.json, Tests/CswapCoreTests/Fixtures/list_policies.json
  - Removed: (none)
- Users: one more deferred tool name in context. The two existing tools and all hooks keep their output.
