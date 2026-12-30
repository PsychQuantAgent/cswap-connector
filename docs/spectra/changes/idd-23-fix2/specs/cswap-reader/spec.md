## MODIFIED Requirements

### Requirement: Reader invokes only read-only cswap commands

The reader SHALL invoke only `cswap list --json` and `cswap auto --once --dry-run --json`. The plugin MUST NOT invoke any other cswap command, including `cswap run`, `cswap add`, `cswap remove`, `cswap config set`, or `cswap auto` without `--dry-run`. The one exception is `cswap switch <number> --json`, which only `AccountSwitcher` SHALL invoke, for `switch-at` and for the switch of a queue.

#### Scenario: Source contains no state-changing invocation

- **WHEN** the plugin source is searched for cswap invocations
- **THEN** every invocation is `cswap list --json` or `cswap auto --once --dry-run --json`, except one `cswap switch` in `AccountSwitcher`

#### Scenario: Switch invocation in another file

- **WHEN** any other source file builds a `cswap switch` argument list
- **THEN** the source-scanning test fails

## ADDED Requirements

### Requirement: Texts from cswap are one line

In every text that cswap reports, the reader SHALL put one space in place of control characters, line breaks and characters that change the direction of the text. So no alias, name or message can add a line to an output or a prompt.

#### Scenario: Texts with control characters

- **WHEN** an alias or an error message has such characters
- **THEN** one space is there instead

##### Example: A line break in an alias

- **GIVEN** the alias of b has a line break, an escape sequence and a right-to-left mark
- **WHEN** the accounts are read
- **THEN** the alias is one line without them, and everything else is the same
