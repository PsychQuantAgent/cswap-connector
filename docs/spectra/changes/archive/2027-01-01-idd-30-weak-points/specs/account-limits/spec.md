## ADDED Requirements

### Requirement: A limit without an organization counts for each account with its address

An older cswap does not report the organization of an account. A limit or a skip that was set then has only the email address. When cswap reports two accounts with this address later, it SHALL hold for both of them until it is set again for one of them by its number, because it is not known which one was meant and keeping one back too much does less harm.

No executable check: the matching of accounts without an organization is tested in `account-identity`.

#### Scenario: Two accounts later

- **WHEN** cswap reports two accounts with the address of a limit that has no organization
- **THEN** the limit holds for both
