## Context

The connector runs cswap through one component, `Reader`, which allows exactly two argument lists. A test scans the sources for any other cswap call. Its MCP server lists exactly two tools. Both limits are written as SHALL clauses in `cswap-reader` and `usage-mcp-tools`.

What cswap offers, checked against cswap 1.7.0:

- `cswap config list --json` prints `{"schemaVersion":1,"path":"…","settings":[{"key":"autoswitch.threshold","value":90.0,"isSet":false},…],"unrecognized":[]}`. A `value` is a number, a string, a boolean or null. `path` is the absolute path of the user's settings file.
- `cswap list --json` adds `threshold` to an account row when the account has its own switch line, and `"disabled": true` when it is held out of rotation. Neither key is present otherwise.
- Nothing in cswap's JSON says whether auto-switch is running: `cswap menubar --service-status` rejects `--json`, and a foreground `cswap auto` is not reported anywhere.

## Goals / Non-Goals

**Goals:**

- Claude can answer "at what usage does cswap switch, and which accounts take part" from one tool call.
- The connector still cannot change cswap's state, and a test still proves it.

**Non-Goals:**

- Setting a threshold, disabling an account, or switching. Changing settings stays a CLI command the user agrees to.
- Computing the switch line that applies to an account. cswap decides that from several settings; a second copy here would drift.
- Reporting whether auto-switch is running. Rejected because it needs scraping human-readable output or searching for processes.
- Passing on settings outside `autoswitch.*`, the settings file's path, or unrecognized keys.
- A version bump or a release.

## Decisions

### One new tool instead of more fields on cswap_usage

`cswap_settings` is a separate tool. Adding the settings to `cswap_usage` would put a second cswap call behind every usage check, and the accounts block it returns is also the text that SessionStart injects.

### Raw values with an explicit limit

The tool prints each value as cswap reports it and marks it `set` or `default`. The text ends with the line `cswap does not report whether auto-switch is running.` so that a threshold is not read as "it will switch".

### Settings values are decoded as any JSON type

A small recursive JSON type holds a value, so a setting whose type changes in a later cswap release is still passed on unchanged instead of failing the whole tool.

### The source guard names the allowed config call

The guard keeps rejecting an argument list that starts with a state-changing subcommand. For `config` it accepts only the exact list `["config", "list", "--json"]`. The guard's pattern is tested against sample source lines, so narrowing it too far fails a test.

## Implementation Contract

**Behaviour:** `tools/list` returns `cswap_usage`, `cswap_switch_preview` and `cswap_settings`. A call to `cswap_settings` runs `cswap config list --json` and then `cswap list --json`, and returns two text items.

**Data shapes:**

- First item, one line per setting and per account:

  ```
  cswap switch settings
  autoswitch.threshold: 80 (set)
  autoswitch.weeklyThreshold: none (default)
  accounts
  - 1 a@example.com · own threshold 70
  - 2 b@example.com · disabled
  * 3 c@example.com (active) · no settings of its own
  cswap does not report whether auto-switch is running.
  ```

- Second item, JSON: `{"accounts":[{"active":false,"disabled":false,"email":"a@example.com","number":1,"threshold":70}],"settings":[{"isSet":true,"key":"autoswitch.threshold","value":80}]}`. `threshold` is null when the account has none.

**Failure modes:** the messages of `cswap-reader` apply. When either cswap call fails, the result is that one message with `isError` true and no settings. A settings payload without a readable `settings` array gives `cswap error: output had no settings`.

**Acceptance criteria:** `swift test` passes, including a test per Example in the delta specs. A manual call against real cswap returns the values that `cswap config list` prints, and `cswap config list` prints the same before and after.

**Scope boundaries:** in scope: the reader, the tool, their tests, and the texts that state the old limits. Out of scope: everything under Non-Goals.

## Risks / Trade-offs

- [An older cswap has no `config list --json`] → It exits non-zero, which maps to the existing `cswap error` message; the other two tools are unaffected.
- [Two cswap calls in one tool] → Each has its own 5-second limit, so the tool can take up to about 10 seconds in the worst case. No hook calls it.
- [Claude reads a threshold as a promise to switch] → The last line of the text and the tool description state the limit.
