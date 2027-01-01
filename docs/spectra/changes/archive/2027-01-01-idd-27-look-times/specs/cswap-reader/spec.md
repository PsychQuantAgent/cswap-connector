## MODIFIED Requirements

### Requirement: Reader fails open with one message per failure

The reader SHALL map each failure to exactly one message and SHALL NOT raise or exit non-zero on behalf of a hook. The messages are fixed per condition. A message SHALL be one line: text that comes from cswap SHALL follow "Texts from cswap are one line".

#### Scenario: Each failure condition maps to its message

- **WHEN** the reader runs under one of the conditions below
- **THEN** it returns the listed message and no account data

##### Example: failure messages

| Condition | Message |
| --- | --- |
| `cswap` not on PATH | `cswap not found; install claude-swap to see account usage` |
| cswap prints `{"schemaVersion":1,"error":{"message":"lock busy"}}` and exits 1 | `cswap error: lock busy` |
| cswap exits 1 with no parsable JSON | `cswap error: exit code 1` |
| cswap does not finish within 5 seconds | `cswap did not answer within 5 s` |
| the same for a read in the background within 30 seconds | `cswap did not answer within 30 s` |
| platform is not macOS | `unsupported platform` |

##### Example: a line break in cswap's message

- **GIVEN** cswap prints an error payload whose message is `first`, a line break and `second`, and exits 1
- **WHEN** the reader maps the failure
- **THEN** the message is `cswap error: first second`

---
### Requirement: Reader bounds every cswap call by a timeout

The reader SHALL terminate a cswap process that has not exited within 5 seconds, or within 30 seconds for a read that neither a session nor a user waits for, and SHALL report the timeout failure. Such reads are the looks of the queue in the background and those of `switch-at` while it waits. It MUST NOT leave the child process running after it returns.

#### Scenario: Slow cswap is terminated

- **WHEN** a cswap call has not exited after 5 seconds
- **THEN** the reader terminates the process and returns `cswap did not answer within 5 s`

##### Example: a child that sleeps for 30 seconds

- **GIVEN** a fake cswap that sleeps for 30 seconds, and a limit shortened to 1 second for the test
- **WHEN** it is run
- **THEN** the call ends with a timeout in under 4 seconds and the child process no longer exists

#### Scenario: A busy Mac

- **WHEN** a look in the background reads cswap
- **THEN** cswap has 30 seconds

##### Example: 30 seconds for a look

- **GIVEN** a cswap that does not answer
- **WHEN** it is read for a hook, and then in the background
- **THEN** the limits are 5 and 30 seconds, and each message names its own
