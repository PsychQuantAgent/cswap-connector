## MODIFIED Requirements

### Requirement: Reader accepts only schemaVersion 1

The reader SHALL decode cswap's stdout as one JSON object and SHALL accept it only when its `schemaVersion` field equals 1. Any other value, or a missing field, MUST produce the failure `unsupported cswap JSON schemaVersion <value>; update cswap-connector`, where `<value>` is the received value or `missing`.

#### Scenario: Version mismatch is reported, not decoded

- **WHEN** cswap prints a JSON object with `schemaVersion` 2
- **THEN** the reader returns the failure `unsupported cswap JSON schemaVersion 2; update cswap-connector` and decodes no accounts

##### Example: rejected schema versions

| cswap output | Failure |
| --- | --- |
| `{"schemaVersion":2,"accounts":[]}` | `unsupported cswap JSON schemaVersion 2; update cswap-connector` |
| `{"accounts":[]}` | `unsupported cswap JSON schemaVersion missing; update cswap-connector` |

### Requirement: Reader bounds every cswap call by a timeout

The reader SHALL terminate a cswap process that has not exited within 5 seconds and SHALL report the timeout failure. It MUST NOT leave the child process running after it returns.

#### Scenario: Slow cswap is terminated

- **WHEN** a cswap call has not exited after 5 seconds
- **THEN** the reader terminates the process and returns `cswap did not answer within 5 s`

##### Example: a child that sleeps for 30 seconds

- **GIVEN** a fake cswap that sleeps for 30 seconds, and a limit shortened to 1 second for the test
- **WHEN** it is run
- **THEN** the call ends with a timeout in under 4 seconds and the child process no longer exists
