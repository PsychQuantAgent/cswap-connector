## MODIFIED Requirements

### Requirement: The user names an account by number, alias or email address

`queue`, `cswap_queue_change` and `switch-at` SHALL take the number of an account in cswap, its alias, its email address or its shown name. The name SHALL be looked up once, first among the names that the queue has shown, and the identity SHALL be kept from then on. When cswap now has another account under that number or name, the change SHALL be refused once, and the output SHALL say that the numbers have changed. This SHALL hold for `switch-at` too. The new numbers SHALL be stored then, also by a dry run, so that `queue show` shows them and the same name is refused only once. An email address that fits more than one account SHALL be refused, with the number and the plan of each.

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

#### Scenario: The numbers changed since they were shown

- **WHEN** cswap has another account under a number than the queue has shown
- **THEN** the number is refused once

##### Example: A dry run

- **GIVEN** a queue that has shown b as 2 and c as 3, and a cswap in which they have changed places
- **WHEN** `queue set 1 3 2 --dry-run` runs twice
- **THEN** the first is refused, `queue show` has the new numbers, and the second is not refused

##### Example: One switch by number

- **GIVEN** the same queue and cswap
- **WHEN** `switch-at --to 3` runs twice
- **THEN** the first exits 2 and says that the numbers have changed, and the second takes b
