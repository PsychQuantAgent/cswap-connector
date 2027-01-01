## MODIFIED Requirements

### Requirement: Reader bounds every cswap call by a timeout

The reader SHALL terminate a cswap process that has not exited within 5 seconds, or within 30 seconds for a read that neither a session nor a user waits for, and SHALL report the timeout failure. Such reads are the looks of the queue in the background and those of `switch-at` in a terminal after its first one. The look with which `switch-at --background` registers a switch is not one of them, also when it switches at once, because the user waits for it. It MUST NOT leave the child process running after it returns.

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

##### Example: The result of a switch

- **GIVEN** a queue that goes on with the account in use at 98%
- **WHEN** a look in the background switches
- **THEN** each of its three reads has 30 seconds

##### Example: Due when it is registered

- **GIVEN** a at 99%
- **WHEN** the user registers a switch from a at 95%, and it is made at once
- **THEN** each read has 5 seconds
