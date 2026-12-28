# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- A plan leaves an account at 100% only when its limit was really reached: cswap reports at least 99%, and Claude Code's session logs hold the error of a request that this account's 5-hour or weekly limit stopped. The percentage alone is rounded, so an account that shows 100% can have quota left. This concerns `--rules use-everything-up` and the last hour before a reset under the default rules; 99% and every `--at` work as before. At least one request fails before such a switch, and that session has to be continued by hand. `--dry-run` says so, and `--status` shows when an account shows 100% but was not stopped yet. (#19)
