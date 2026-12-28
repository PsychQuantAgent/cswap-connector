## ADDED Requirements

### Requirement: A registration keeps its version

A LaunchAgent SHALL start the program of the version that registered it until the switch or plan ends, also after an update of the plugin, a restart or a crash. A registration of 0.6.0 or older SHALL go on with the program in `${CLAUDE_PLUGIN_DATA}/bin`. `--status` and `--cancel` of a newer version SHALL work on both. A plan that `--replace` registers SHALL use the version of the command, and when it cannot be registered, the plan before SHALL go on with its own version.

#### Scenario: Crash after an update

- **WHEN** a watcher ends unexpectedly after a newer version was installed
- **THEN** launchd starts it again with the version that registered it

#### Scenario: Replaced by a newer version

- **WHEN** a newer version replaces the running plan of an older one
- **THEN** the new plan runs with the newer version
