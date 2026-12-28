# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- After a switch by `switch-at`, for one switch or a plan, running sessions learn which account is in use now, why, and how much of it is used: working sessions and their agents after their next tool calls, idle sessions with the next message (#21).
- A session that the 5-hour or weekly limit of the old account stopped is told to go on 2 to 7 minutes after the switch. You no longer have to continue it yourself (#21).
- A proposal of cswap that was recorded before a switch is no longer shown after it.
- Each version of the plugin now has its own program. Before, an open session with an older plugin replaced the program of the newer one, and a registered switch or plan could go on with another version after a restart. The first session after the update downloads the program once more. (#22)
- A registered switch or plan keeps the version that registered it until it ends. (#22)
- Versions that were not used for 14 days, are not registered and do not run are removed. (#22)
