# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- The queue also pauses when the third switch within an hour was one of `switch-at` that you took back by hand. Before, it still made a fourth (#50).
- When nobody has seen the result of a switch and its target is in use, a pause says so instead of "changed by hand", also for a switch that an earlier queue made (#51).
- A request that the limit of an account stopped counts also after the clock of the Mac was set back, so an account at 100% is left then too (#46).
