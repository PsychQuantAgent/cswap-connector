## MODIFIED Requirements

### Requirement: Reader invokes only read-only cswap commands

The reader SHALL invoke only `cswap list --json` and `cswap auto --once --dry-run --json`. The plugin MUST NOT invoke any other cswap command, including `cswap run`, `cswap add`, `cswap remove`, `cswap config set`, or `cswap auto` without `--dry-run`. The one exception is `cswap switch <email> --json`, which only `AccountSwitcher` SHALL invoke, for the `switch-at` subcommand.

#### Scenario: Source contains no state-changing invocation

- **WHEN** the plugin source is searched for cswap invocations
- **THEN** every invocation is `cswap list --json` or `cswap auto --once --dry-run --json`, except one `cswap switch` in `AccountSwitcher`

#### Scenario: Switch invocation in another file

- **WHEN** any other source file builds a `cswap switch` argument list
- **THEN** the source-scanning test fails
