# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- After a switch by `switch-at`, for one switch or a plan, running sessions learn which account is in use now, why, and how much of it is used: working sessions and their agents after their next tool calls, idle sessions with the next message (#21).
- A session that the 5-hour or weekly limit of the old account stopped is told to go on 2 to 7 minutes after the switch. You no longer have to continue it yourself (#21).
- A proposal of cswap that was recorded before a switch is no longer shown after it.
