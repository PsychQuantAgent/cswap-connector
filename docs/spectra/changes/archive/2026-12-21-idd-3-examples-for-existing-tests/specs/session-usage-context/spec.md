## MODIFIED Requirements

### Requirement: Account lines show only windows the account has

Each account line SHALL include a window only when cswap reports it. A window whose `pct` is null SHALL be shown as `n/a`. An account without a `fiveHour` window SHALL NOT show a 5-hour entry.

#### Scenario: Ultra account without a 5-hour window

- **WHEN** an account's `usage` has no `fiveHour` key
- **THEN** its line contains no `5h` entry

##### Example: with and without a 5-hour window

- **GIVEN** account 1 with `fiveHour` 42.5 % and `sevenDay` 10 %, account 3 without `fiveHour`, and the time zone Asia/Taipei
- **WHEN** their lines are rendered
- **THEN** account 1 reads `- 1 a@example.com · Max 5x · 5h 42.5% (resets 11-23 16:00) · 7d 10% (resets 11-28 08:00)`, and the line for account 3 contains no `5h`

### Requirement: Stale or unavailable usage is labelled

When an account's `usageStatus` is not `ok`, its line SHALL use `lastGoodUsage` and append `(as of N min ago)`, where N is `lastGoodAgeSeconds` divided by 60 and rounded down. When `lastGoodUsage` is absent, the line SHALL show `usage unavailable (<usageError>)`, with `unknown` when `usageError` is absent.

#### Scenario: Stale reading is not shown as fresh

- **WHEN** an account has `usageStatus` `unavailable`, `lastGoodUsage` present and `lastGoodAgeSeconds` 754
- **THEN** its line ends with `(as of 12 min ago)`

##### Example: stale and missing readings

| Account | Line |
| --- | --- |
| #2, `lastGoodUsage` with `sevenDay` 9 %, `lastGoodAgeSeconds` 754 | `- 2 b@example.com · Ultra · 7d 9% (resets 11-30 14:00) (as of 12 min ago)` |
| #5, no `lastGoodUsage`, `usageError` `http-429` | `- 5 e@example.com · usage unavailable (http-429)` |
| #6, no `lastGoodUsage`, no `usageError` | `- 6 f@example.com · usage unavailable (unknown)` |

### Requirement: SessionStart fails open

On any reader failure the hook SHALL output only the line `cswap-connector: <reader message>` as additional context, SHALL exit with code 0, and SHALL NOT delay the session beyond its 8-second hook timeout.

#### Scenario: cswap missing

- **WHEN** a session starts on a machine without cswap
- **THEN** the additional context is exactly `cswap-connector: cswap not found; install claude-swap to see account usage`

##### Example: cswap not on PATH

- **GIVEN** no `cswap` on PATH
- **WHEN** the SessionStart hook runs
- **THEN** its `additionalContext` is exactly `cswap-connector: cswap not found; install claude-swap to see account usage`
