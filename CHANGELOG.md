# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- `switch-at` ends when nobody knows the result of 3 attempts within an hour, for example because cswap does not answer. Before, it went on up to 8 times an hour, and frequent switching can get accounts flagged (#43)
- When a `switch-at` in a terminal switches while a queue runs, the pause names it and no longer says "changed by hand" (#43)
- A proposal says when the plans of the accounts were not compared, because the accounts could not be read, for example with a slow cswap (#45)
