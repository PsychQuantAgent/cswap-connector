## MODIFIED Requirements

### Requirement: The user hears when no other account is offered

When the account in use has reached a limit of its own below 100% and no other account is offered, the user SHALL be told once for this limit: what was used, and why each of the others is not offered. It is no question, and the question SHALL still come when an account is offered again. After a change that moves this limit, the user SHALL be told again. The text SHALL name the accounts that `queue switch` takes all the same, or none. After a rate limit, cswap's own choice SHALL NOT be proposed when an account of the running queue is not offered because of a skip or a limit of its own, and in every other state, also without a queue, when that choice is such an account, or when this cannot be known: `limits.json` cannot be read, or the user has a limit below 100% or a skip for that address and the accounts cannot be read. Claude SHALL be told the limit or the skip as the reason, and not another obstacle of the account. Claude SHALL be told that instead, without a notification. This does not keep an account with a larger plan from being proposed in place of one with a small plan (capability `switch-proposal`).

#### Scenario: No other account is offered

- **WHEN** the account in use is at its limit, and the others are skipped or at theirs
- **THEN** the user hears it once

##### Example: Said once, and asked later

- **GIVEN** a with a limit of 60%, b at 40% with a limit of 40%, and c skipped
- **WHEN** a break comes at 61%, one at 70%, and one after the limit of b was removed
- **THEN** the first shows one line with the reasons for b and c, the second nothing, and the third asks about b

##### Example: A rate limit

- **GIVEN** a queue of a and b, and b skipped
- **WHEN** a limit stops a session of a
- **THEN** Claude is told that b is skipped, and gets no `cswap switch` to b

##### Example: Raised and lowered again

- **GIVEN** the same with a at 61%, after the line was shown
- **WHEN** the limit of a is set to 85% and then to 60% again, and a break comes
- **THEN** the line comes once more

##### Example: Only what can be named

- **GIVEN** the same, with c at 20%
- **WHEN** a break comes, and then the queue goes on, and a limit stops a session, at first with c at 20% and then at 100%
- **THEN** the line names b and c, Claude is told that c can be named, and then none

##### Example: A rate limit while the queue does not run

- **GIVEN** b skipped, c with a limit of 60%, and a queue that was paused, stopped, or left by a switch by hand
- **WHEN** a limit stops a session, and cswap would take b, or c at 20%, or c at 60%
- **THEN** b is not proposed, c is at 20% and not at 60%, and Claude is told why
