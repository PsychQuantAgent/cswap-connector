## ADDED Requirements

### Requirement: The released program holds no symbols

The release step SHALL remove the symbols that only a debugger reads before it signs the program, and SHALL run the tests that start the program with that one and not only with the one of a debug build. A release SHALL stop when one of them fails.

No executable check: this is a step of `make release-signed` on the Mac of the maintainer. `make test-universal` runs it without signing for a release.

#### Scenario: A release

- **WHEN** `make release-signed` runs
- **THEN** the program in `dist` has no local symbols, still runs on both kinds of processor, and has passed the tests that start it
