# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- **Limits of single accounts.** `queue limit` sets how much of its week one account may be used: usually, in the last 24 hours before its weekly reset, and in the last hour; for good or for one week. The queue leaves the account there, asks about it there for the last time, and offers it again when the limit rises. When no other account is offered, you are told once.
- **`queue skip`** leaves an account out until its weekly reset. It keeps its place and its limits.
- **`queue undo`** takes back the last change of the queue, and a second one brings it back.
- All three are actions of `cswap_queue_change` too. None of them switches an account.
- After an update, reload or restart sessions that are still open with 0.8.0: they cannot use a queue in which an account has a limit or is skipped. (#33)
