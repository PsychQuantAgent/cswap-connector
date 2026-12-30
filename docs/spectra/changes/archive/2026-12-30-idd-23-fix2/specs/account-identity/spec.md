## MODIFIED Requirements

### Requirement: A switch goes by the number and is checked by the identity

To switch, the program SHALL find the identity in the account list that it has just read, run `cswap switch` with the number that the account has there, read the list again, and compare the identity of the active account. When the organization is known, a row without one SHALL NOT count as that account. When the identity is not in the list, or is there more than once, it SHALL NOT run `cswap switch`.

#### Scenario: From one to the other

- **WHEN** the user agrees to switch between two accounts with one email address
- **THEN** cswap gets the number of the target, and the switch counts only when the target is active

##### Example: There and back

- **GIVEN** a queue of the personal account of a (number 1), b (number 2) and the team account of a (number 3)
- **WHEN** the user agrees to the team account, and later to the personal one
- **THEN** cswap got `switch 3` and `switch 1`, and the history has both switches

#### Scenario: cswap activates the wrong one

- **WHEN** another account with the same email address is active after `cswap switch`
- **THEN** the switch does not count, and the queue is paused and says what is in use

##### Example: The personal account instead of the team account

- **GIVEN** b is in use, and a cswap that activates the personal account of a for every switch to a
- **WHEN** the user agrees to the team account of a
- **THEN** the answer says that it was not switched to the team account, the history has no switch, and the queue is paused

#### Scenario: The numbers have changed

- **WHEN** the user has moved accounts in cswap since the queue was set
- **THEN** the switch goes to the same account as before

##### Example: Moved to another number

- **GIVEN** a queue in which c had the number 3
- **WHEN** c has the number 1 now, and the user agrees to c
- **THEN** cswap gets `switch 1`, and c is in use

##### Example: Refused until it was shown again

- **GIVEN** a queue that has shown b as 2 and c as 3, and a cswap in which c has 2 and b has 3 now
- **WHEN** the user names 3, once and then again
- **THEN** the first is refused and says that the numbers have changed, and the second one switches to b

##### Example: A yes to a question

- **GIVEN** a question that offered `a@example.com (account 3)`, the team account
- **WHEN** cswap has given it another number, and the user says yes to that name
- **THEN** the team account is in use

#### Scenario: Not one account

- **WHEN** cswap lists an identity twice, or not any more
- **THEN** nothing is switched

##### Example: Listed twice

- **GIVEN** cswap lists b under two numbers
- **WHEN** a switch to b is tried
- **THEN** cswap gets no `switch`, and the error says why

#### Scenario: The organization is missing

- **WHEN** cswap reports the active account without its organization
- **THEN** it is not taken for an account whose organization is known

##### Example: Not taken for the target

- **GIVEN** a switch to the team account of a
- **WHEN** the active row has the email address of a and no organization
- **THEN** the switch does not count, and the queue is paused

---
### Requirement: The user names an account by number, alias or email address

`queue`, `cswap_queue_change` and `switch-at` SHALL take the number of an account in cswap, its alias, its email address or its shown name. The name SHALL be looked up once, first among the names that the queue has shown, and the identity SHALL be kept from then on. When cswap now has another account under that number or name, the change SHALL be refused once, and the output SHALL say that the numbers have changed. An email address that fits more than one account SHALL be refused, with the number and the plan of each.

#### Scenario: An email address of two accounts

- **WHEN** the user names an account by an email address that two accounts have
- **THEN** nothing is changed, and the answer lists both with number and plan

##### Example: The candidates

- **GIVEN** the accounts 1 `a@example.com` (Max 20x) and 3 `a@example.com` (Team)
- **WHEN** `queue add a@example.com`, `queue switch a@example.com` or `switch-at --to a@example.com` runs
- **THEN** each is refused, and names `1 (Max 20x)` and `3 (Team)`

#### Scenario: By number, alias or shown name

- **WHEN** the user names one of two accounts with one email address in one of these ways
- **THEN** that one is meant

##### Example: Added, moved and removed

- **GIVEN** a queue of the personal account of a and b, and the team account of a with the number 3 and the alias `team`
- **WHEN** `queue add 3`, `queue move team 2` and `queue remove 'a@example.com (Team)'` run
- **THEN** the team account is added, moved and removed, and the personal one stays

##### Example: One switch in advance

- **GIVEN** the personal account of a is in use and has the number 1, and its team account has the number 3
- **WHEN** `switch-at --from 1 --to 3 --at 95` runs and the personal account reaches 95%
- **THEN** cswap gets `switch 3`, and the output names both with their plans

#### Scenario: Registered while the numbers change

- **WHEN** cswap gives other numbers between the check of `switch-at` and its registration
- **THEN** the accounts that were found stay

##### Example: The accounts stay

- **GIVEN** `switch-at --from 1 --to 3`, where 1 is the personal and 3 the team account of a
- **WHEN** the two have changed places in cswap before it is registered
- **THEN** the switch is registered from the personal to the team account

---
### Requirement: A queue file without identities takes them over

A `queue.json` that was written without `organizationUuid` SHALL take it over from the account list at the next look, for every email address that one account has. When more than one account has it, the queue SHALL pause and say why, and SHALL NOT go on until the order was set again, also when only one account has it later.

#### Scenario: One account has the email address

- **WHEN** the next look finds one account for a stored email address
- **THEN** the queue goes on with its order, its rules and its asked points

##### Example: Taken over

- **GIVEN** a stored queue of a and b without `organizationUuid`, in which a was asked about
- **WHEN** cswap reports both with an `organizationUuid`
- **THEN** the queue runs, the point stays asked, and the file has both identities

#### Scenario: Two accounts have it

- **WHEN** the next look finds two accounts for a stored email address
- **THEN** the queue is paused, and nothing is switched

##### Example: Which one is not known

- **GIVEN** a stored queue of a and b without `organizationUuid`
- **WHEN** cswap reports a personal and a team account of a
- **THEN** the queue is paused, `queue resume` is refused, and after `queue set 1 2` it can go on

##### Example: Only a new order ends it

- **GIVEN** a stored queue of a and b that is paused because two accounts have the email address of a
- **WHEN** one of the two is removed from cswap
- **THEN** `queue resume` is still refused, and it works after `queue set 1 2`
