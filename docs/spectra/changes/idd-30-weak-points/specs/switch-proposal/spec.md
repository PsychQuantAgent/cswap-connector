## ADDED Requirements

### Requirement: Hooks at the same moment do not repeat each other

When several hooks of one session run at the same moment, one of them SHALL show the notification about a rate limit, and one SHALL give a stored proposal or question to Claude. The others SHALL print nothing of it.

#### Scenario: Two hooks at the same moment

- **WHEN** hooks of one session run at the same moment
- **THEN** each text comes once

##### Example: One of them

- **GIVEN** a rate limit, and cswap that proposes b
- **WHEN** twelve hooks handle the failure at once, and then twelve handle the next prompt at once
- **THEN** one notification and one proposal are printed
