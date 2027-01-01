## MODIFIED Requirements

### Requirement: The wrapper reports failures for switch-at

When the wrapper script cannot run the binary, it SHALL print one line to stderr and exit 7 for `queue`, `switch-at` and `plan-rules`, and SHALL still exit 0 for every other subcommand. This SHALL also hold for a program named by `CSWAP_CONNECTOR_BIN` that cannot be started, with the shell that macOS has as `/bin/sh` unless someone has changed it. When the binary is missing, these three SHALL start or join the background install and wait for it.

#### Scenario: Binary cannot be installed

- **WHEN** the wrapper runs `queue` or `switch-at` and the binary is missing and cannot be downloaded
- **THEN** it exits 7 with one line on stderr

##### Example: No download

- **GIVEN** no binary, and a release that cannot be downloaded
- **WHEN** the wrapper runs `queue --status`, `switch-at --status` and `plan-rules --status`
- **THEN** each exits 7 with one line on stderr

##### Example: An override that cannot be started

- **GIVEN** `CSWAP_CONNECTOR_BIN` names a file that is marked as a program and that this Mac cannot run
- **WHEN** the wrapper runs `switch-at`, `queue` and `plan-rules`, and then hooks
- **THEN** the first three exit 7 with a line on stderr, and the hooks exit 0
