## MODIFIED Requirements

### Requirement: Reader invokes only read-only cswap commands

The reader SHALL invoke only `cswap list --json`, `cswap auto --once --dry-run --json` and `cswap config list --json`. The plugin MUST NOT invoke any other cswap command, including `cswap run`, `cswap add`, `cswap remove`, `cswap import`, `cswap threshold`, `cswap disable`, `cswap enable`, `cswap priority`, `cswap config set`, `cswap config unset`, or `cswap auto` without `--dry-run`. The one exception is `cswap switch <email> --json`, which only `AccountSwitcher` SHALL invoke, for the `switch-at` subcommand. The reader SHALL take the call to run from a closed list of these three, so that it can pass no other argument list to cswap, and cswap SHALL be started from two places in the source: the reader and `AccountSwitcher`.

#### Scenario: Source contains no state-changing invocation

- **WHEN** the plugin source is searched for cswap invocations
- **THEN** every invocation is `cswap list --json`, `cswap auto --once --dry-run --json` or `cswap config list --json`, except one `cswap switch` in `AccountSwitcher`

##### Example: argument lists the source guard accepts and rejects

| Argument list in a source file other than `AccountSwitcher.swift` | Guard |
| --- | --- |
| `["config", "list", "--json"]` | accepted |
| `["config", "set", "autoswitch.threshold", "80"]` | rejected |
| `["config", "unset", "autoswitch.threshold"]` | rejected |
| `["config"]` | rejected |
| `["switch", "2"]` | rejected |
| `["threshold", "2", "80"]` | rejected |
| `["disable", "2"]` | rejected |
| `["auto", "--once", "--json"]` | rejected |
| `["switch" /* target follows */, "2"]` | rejected |

#### Scenario: Switch invocation in another file

- **WHEN** any other source file builds a `cswap switch` argument list
- **THEN** the source-scanning test fails
