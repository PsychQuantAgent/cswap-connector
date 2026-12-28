# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- A plan leaves an account at 100% only when its limit was really reached: cswap reports at least 99%, and Claude Code's session logs hold the error of a request that this account's 5-hour or weekly limit stopped. The percentage alone is rounded, so an account that shows 100% can have quota left. This concerns `--rules use-everything-up` and the last hour before a reset under the default rules; 99% and a given usage or time work as before. At least one request fails before such a switch, and that session has to be continued by hand. `--dry-run` says so, and `--status` shows when an account shows 100% but was not stopped yet. (#19)
- `--at` also accepts 100, for one switch and for an account of a plan, with the same meaning. In a plan such an account stays in use over its reset, unlike under `use-everything-up`. (#19)
- An account at 99% or more is never switched to, also when its `--at` is higher. Before, `--at 99.9` could switch to an account at 99.5%. (#19)
