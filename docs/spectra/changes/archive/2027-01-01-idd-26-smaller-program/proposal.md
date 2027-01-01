## Why

The released program grew from 11 to 45 MB, and each version keeps its own copy for at least 14 days (#26).

## What Changes

- The release step strips the program: about 23 MB
- `make test-universal` runs the tests that start the program with the released one
- The sizes in the comments are right

What made it grow: symbols are more than half of it (11.7 of 21.8 MB for one processor). Of the code, the MCP SDK 1.0 has 4.9 MB, which is needed for the protocol; the statistics library has about 1 MB.

## Capabilities

### New Capabilities

(none)

### Modified Capabilities

- `program-install`: what a release does to the program

## Impact

- Affected specs: program-install
- Affected code:
  - Modified: Makefile, plugins/cswap-connector/bin/cswap-connector-wrapper.sh, Sources/CswapCore/ProgramVersions.swift, Tests/CswapCoreTests/MCPTests.swift, CHANGELOG.md
