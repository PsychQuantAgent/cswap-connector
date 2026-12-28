## Why

All versions of the plugin store their program in one file, `bin/cswap-connector`. Claude Code sessions keep the plugin they started with. So an open session with an older plugin replaces the newer program with its own, again and again, and a registered switch or plan continues with whatever version is there when it is started again. Requirement: PsychQuantAgent/cswap-connector#22.

## What Changes

- Each version has its program in a folder of its own, with its own install lock, note of a failed download and download file.
- A switch or plan is started again with the version that registered it, until it ends.
- Versions that nothing uses are removed.
- `bin/`, which 0.6.0 and older use, is left alone.

## Capabilities

### New Capabilities

- `program-install`: where the program of each version is, and when an old one is removed.

### Modified Capabilities

- `switch-at`: which program a registration starts.

## Impact

- Affected code: plugins/cswap-connector/bin/cswap-connector-wrapper.sh, Sources/CswapCore (new ProgramVersions.swift), Sources/cswap-connector/main.swift.
- Affected texts: README.md, CHANGELOG.md, plugins/cswap-connector/CLAUDE.md.
- The first session after the update downloads the program again, also on macOS 13 and 14, because it is expected in another folder.
- Users get it only with a version bump and a matching release, which is a separate step.
