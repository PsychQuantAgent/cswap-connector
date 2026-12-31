## MODIFIED Requirements

### Requirement: Rate-limit failure records cswap's proposal

The plugin SHALL register a StopFailure command hook with matcher `rate_limit`. When a queue names an account to go to, the hook SHALL propose that one ("Rate-limit failure names the next account of the queue"). Otherwise it SHALL run the reader's dry-run tick, unless the queue keeps an account back because of what the user set for it. When the user keeps back the account that the tick names, also without a running queue, the pending file SHALL say that instead, without a notification (both: capability `account-limits`). On a `switch` outcome it SHALL write `pending/<session_id>.json` under the plugin data directory, holding the proposed account, the trigger and the creation time, and, when `notified/<session_id>` does not exist under the plugin data directory, SHALL create it and return a `terminalSequence` containing an OSC 9 notification that names the proposed account. A later `switch` outcome in the same session SHALL write the pending file and SHALL NOT return a notification. On `no-switch`, `blocked` or any reader failure it SHALL write nothing and return nothing.

#### Scenario: Burst throttling on an account with quota

- **WHEN** a turn ends with `error` `rate_limit` and the dry-run outcome is `no-switch`
- **THEN** no pending file is written and no notification is emitted

#### Scenario: Active account at its limit

- **WHEN** a turn ends with `error` `rate_limit` and the dry-run outcome is `switch` to account 2 `b@example.com`
- **THEN** `pending/<session_id>.json` names account 2 and the hook returns a `terminalSequence` OSC 9 notification naming `b@example.com`

##### Example: No queue, so cswap proposes

- **GIVEN** no queue, and a dry run with the outcome `switch` to b
- **WHEN** a rate limit stops the session
- **THEN** the pending file names b, and the notification names b

#### Scenario: Second proposal in the same session

- **WHEN** a second `rate_limit` failure in the same session again yields a `switch` outcome
- **THEN** the pending file is rewritten with the new proposal and the hook returns no `terminalSequence`

##### Example: first and second switch in one session

- **GIVEN** a dry-run outcome `switch` to account 2 `b@example.com`, trigger `at-limit`
- **WHEN** two `rate_limit` failures happen in session `s1`
- **THEN** each writes `pending/s1.json` naming account 2, the first returns an OSC 9 `terminalSequence` that contains `b@example.com`, and the second returns nothing
