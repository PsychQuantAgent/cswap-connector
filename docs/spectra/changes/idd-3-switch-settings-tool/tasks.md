## 1. Reader

- [ ] 1.1 "Reader invokes only read-only cswap commands" covers the third invocation: `Reader` has exactly three argument lists, and "The source guard names the allowed config call" holds, so the guard accepts `["config", "list", "--json"]` and rejects every other row of the Example "argument lists the source guard accepts and rejects". Verify: `ReaderTests` has a test marked `spec-example: cswap-reader / argument lists the source guard accepts and rejects` that runs the guard's pattern on each row, and the scan of the package sources passes.
- [ ] 1.2 [after: 1.1] "Reader decodes the switch settings": a settings call on `Reader` returns the `autoswitch.*` entries in order, with "Settings values are decoded as any JSON type", and maps each failure to its message. Verify: `SettingsTests` has tests marked `spec-example: cswap-reader / mixed value types` and `spec-example: cswap-reader / settings failures`, both seen failing before the implementation.
- [ ] 1.3 "Reader decodes each account's own switch settings": decoded accounts carry a threshold only when cswap reports one, and are disabled only when cswap reports `disabled` as true. Verify: `SettingsTests` has a test marked `spec-example: cswap-reader / three accounts`, seen failing before the implementation.

## 2. MCP tool

- [ ] 2.1 [after: 1.2, 1.3] "cswap_settings reports the switch settings as cswap reports them", following "One new tool instead of more fields on cswap_usage" and "Raw values with an explicit limit": the tool returns the text block and the JSON object of the Implementation Contract. Verify: `MCPTests` has a test marked `spec-example: usage-mcp-tools / one threshold set, one account with its own line, one disabled` that calls the built server over stdio and checks the exact lines, the JSON and the absence of the settings path.
- [ ] 2.2 [after: 2.1] "MCP server exposes only its read-only tools" replaces "MCP server exposes exactly two read-only tools": `tools/list` returns exactly three tools with no required input. Verify: the `MCPTests` tool-list test, marked `spec-example: usage-mcp-tools / exact tool list`.
- [ ] 2.3 [after: 2.1] "Tool failures are reported as tool errors" holds for a tool with two cswap calls: either failure is returned alone. Verify: `MCPTests` has a test marked `spec-example: usage-mcp-tools / settings tool with one failing call` covering both rows.

## 3. Texts

- [ ] 3.1 [after: 2.2] The README, the plugin's `CLAUDE.md`, the `cswap-switch` skill, the `main.swift` usage text and the source comments state three tools and three invocations, and the skill says when to use `cswap_settings` and that it does not show whether auto-switch is running. Verify: content review, and a search of those files for "two" finds no statement of the old limits.

## 4. Check against real cswap

- [ ] 4.1 [after: 2.3] The built server returns the real settings and changes nothing. Verify: a `cswap_settings` call to the debug binary returns the values that `cswap config list` prints, and the output of `cswap config list` is identical before and after.
