# program-install Specification

## Purpose

Where the wrapper keeps the program of each plugin version, and when an old version is removed.

## Requirements

### Requirement: Each version has its own program

The wrapper SHALL start `${CLAUDE_PLUGIN_DATA}/versions/<version>/cswap-connector` and install it there, where `<version>` is the plugin version, or 0.2.0 on macOS 13 and 14. The install lock, the note of a failed download and the download file SHALL be in the same folder. The wrapper SHALL NOT read, write or remove anything in `${CLAUDE_PLUGIN_DATA}/bin`. `CSWAP_CONNECTOR_BIN` SHALL override all of this.

#### Scenario: An open session with 0.6.0

- **WHEN** hooks of an open session with 0.6.0 and of a session with this version run in turns
- **THEN** each session runs its own version, and each version is downloaded once

#### Scenario: Two versions install at once

- **WHEN** two versions are missing and both are started
- **THEN** both installs run at the same time, and neither waits for the other or fails with it

---
### Requirement: The usual case is not slower

When the program is installed, the wrapper SHALL start no more processes than in 0.6.0 before it runs the program. It SHALL note the use of its version, and a failure to note it SHALL NOT be visible.

#### Scenario: The folder cannot be written to

- **WHEN** the note cannot be written
- **THEN** the program runs and the wrapper prints nothing

---
### Requirement: A program that cannot be started does not block

When the program is gone at the moment the wrapper starts it, a hook SHALL exit 0, and `queue`, `switch-at` and `plan-rules` SHALL exit 7. When the folder of the version cannot be created, no command SHALL wait for an install. An installer that gets the lock after another one has finished SHALL NOT download again.

#### Scenario: Removed at that moment

- **WHEN** the program is removed after the wrapper found it and before it starts
- **THEN** a hook ends without an error

##### Example: A hook passes, a command fails

- **GIVEN** a file in place of the program that cannot be started
- **WHEN** the wrapper starts it for a hook, for `queue` and for `switch-at`
- **THEN** the hook exits 0, and the two commands exit 7

---
### Requirement: Unused versions are removed

The background update that session starts begin SHALL remove a version only when all of these hold: it was neither installed nor started by the wrapper in the last 14 days, no LaunchAgent file of the user starts it, and it does not run. It SHALL remove nothing when the running programs are not known, when a LaunchAgent file of the connector cannot be read, or while a registration of any label is being changed. It SHALL check the last use again directly before it deletes a program. No prompt SHALL start the clean-up.

#### Scenario: A registration that runs longer than 14 days

- **WHEN** a LaunchAgent starts a version that no session uses any more
- **THEN** that version stays until the LaunchAgent is gone or starts another version

##### Example: Kept while it is registered

- **GIVEN** a version that was not used for 100 days and that a LaunchAgent starts
- **WHEN** the clean-up runs before and after the LaunchAgent is removed
- **THEN** only the second one removes the version

#### Scenario: A session that was left open

- **WHEN** the MCP server of an old version still runs, and the session was not used for a month
- **THEN** that version stays

#### Scenario: Removed all the same

- **WHEN** a session of a removed version starts its MCP server again
- **THEN** the program is downloaded again

---
### Requirement: Only version folders are removed

The clean-up SHALL touch only a folder directly under `versions/` whose name is three numbers separated by dots, that is not a symbolic link, and that contains nothing but files the wrapper makes. Everything else SHALL stay as it is.

#### Scenario: Another file in the folder

- **WHEN** an old version folder also contains a file that the wrapper does not make
- **THEN** nothing in it is removed

---
### Requirement: The released program holds no symbols

The release step SHALL remove the symbols that only a debugger reads before it signs the program, and SHALL run the tests that start the program with that one and not only with the one of a debug build. A release SHALL stop when one of them fails.

No executable check: this is a step of `make release-signed` on the Mac of the maintainer. `make test-universal` runs it without signing for a release.

#### Scenario: A release

- **WHEN** `make release-signed` runs
- **THEN** the program in `dist` has no local symbols, still runs on both kinds of processor, and has passed the tests that start it
