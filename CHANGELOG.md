# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

### Changed

- After a rate limit and in `cswap_switch_preview`, an account with a small plan (Pro, Team or Free) is no longer proposed in place of one with a larger plan. When there is a reason against every larger one, the small one is proposed, and the text has the reasons. An account that you put into a queue is used whatever its plan is (#29)
- `queue show` and `cswap_queue` draw the queue as a line: the account in use, those that wait, and below them those that rest, with the reason, when they come back, and whether at the end or at their place. Each account has a bar with the point where it is left. The number of an account now stands in front of its address, and what is shown is the usage, not what is left. The JSON is the same (#41)
