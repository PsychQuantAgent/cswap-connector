# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

### Added

- The plugin says in time that an account has to be signed in again, or that its login ends within 3 days: in the accounts block, in `cswap_usage`, in the queue, and as the reason why `queue switch` refuses an account or `switch-at` waits. The queue passes over such an account, which keeps its place, and reminds you at breaks (#34)
- The skill has a method for the question which account is best now: it leaves out what cannot be used, compares when quota expires with how long it lasts, and gives its reasons. When it sets up a queue, it settles the limits and the logins in the same step (#32)

### Changed

- After a rate limit and in `cswap_switch_preview`, an account with a small plan (Pro, Team or Free) is no longer proposed in place of one with a larger plan. When there is a reason against every larger one, the small one is proposed, and the text has the reasons. An account that you put into a queue is used whatever its plan is (#29)
- `queue show` and `cswap_queue` draw the queue as a line: the account in use, those that wait, and below them those that rest, with the reason, when they come back, and whether at the end or at their place. Each account has a bar with the point where it is left. The number of an account now stands in front of its address, and what is shown is the usage, not what is left. The JSON is the same (#41)
