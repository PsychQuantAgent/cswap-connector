# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- Each version of the plugin now has its own program. Before, an open session with an older plugin replaced the program of the newer one, and a registered switch or plan could go on with another version after a restart. The first session after the update downloads the program once more. (#22)
- A registered switch or plan keeps the version that registered it until it ends. (#22)
- Versions that were not used for 14 days, are not registered and do not run are removed. (#22)
