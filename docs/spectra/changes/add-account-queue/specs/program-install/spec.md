## MODIFIED Requirements

### Requirement: A program that cannot be started does not block

When the program is gone at the moment the wrapper starts it, a hook SHALL exit 0, and `queue`, `switch-at` and `plan-rules` SHALL exit 7. When the folder of the version cannot be created, no command SHALL wait for an install. An installer that gets the lock after another one has finished SHALL NOT download again.

#### Scenario: Removed at that moment

- **WHEN** the program is removed after the wrapper found it and before it starts
- **THEN** a hook ends without an error

##### Example: A hook passes, a command fails

- **GIVEN** a file in place of the program that cannot be started
- **WHEN** the wrapper starts it for a hook, for `queue` and for `switch-at`
- **THEN** the hook exits 0, and the two commands exit 7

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
