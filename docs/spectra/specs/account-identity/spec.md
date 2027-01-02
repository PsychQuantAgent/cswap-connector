# account-identity Specification

## Purpose

Which account is meant. Two accounts can have the same email address, for example a personal one and one of a team, and the number of an account in cswap can change.

### Words used here

- **identity**: the email address and the `organizationUuid` that cswap reports. An older cswap reports no `organizationUuid` at all; then the email address alone is the identity.
- **shown name**: what the user and Claude see. It is the email address when no other account in cswap has it. Otherwise the plan is added, as in `a@example.com (Team)`, or the number, as in `a@example.com (account 3)`, when the plans are the same or not known.

## Requirements

### Requirement: Accounts are told apart by their identity

The program SHALL compare and store accounts by their identity: in the queue with the reminders that were told and its started switch, in the history, in the recorded percentages and what is worked out from them, in the notice to sessions, and in `switch-at`. A number SHALL NOT be stored as the identity.

#### Scenario: Both are in the queue

- **WHEN** two accounts with one email address are in the queue
- **THEN** each has its own place, usage, resets and reminders

##### Example: The team account comes next

- **GIVEN** a queue of the personal account of a (in use, 85%), the team account of a (20%) and b
- **WHEN** the queue looks
- **THEN** a reminder comes once, and names `a@example.com (Team)` as the next account

#### Scenario: A switch by hand between the two

- **WHEN** the user switches with cswap from one of them to the other
- **THEN** the queue is paused, as after every switch by hand

##### Example: Noticed although the email address is the same

- **GIVEN** the personal account of a is in use in the queue
- **WHEN** cswap reports the team account of a as active
- **THEN** the queue is paused, and the reason names both with their plans

#### Scenario: The estimate

- **WHEN** both have been in use
- **THEN** the percentages and what 1% is worth are kept apart

##### Example: Two keys

- **GIVEN** readings of the personal account of a, and then of the team account of a
- **WHEN** the value of 1% is worked out
- **THEN** each has a value of its own, and the change from one to the other is no use

#### Scenario: An older cswap

- **WHEN** cswap reports no `organizationUuid`
- **THEN** the email address is the identity, and the queue works as before

##### Example: Without the field

- **GIVEN** a cswap that reports a, b and c without `organizationUuid`
- **WHEN** a queue is set and the user agrees to a switch to b
- **THEN** b is in use, and the queue goes on

---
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

##### Example: A yes to a proposal

- **GIVEN** a proposal that named `a@example.com (account 3)`, the team account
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

---
### Requirement: A name that is shown fits one account

The lines for the user, the dialog, `queue show`, the queue tools, the notice, the reports and every command that the plugin proposes SHALL use the shown name or the number. An `organizationUuid` SHALL NOT be shown.

#### Scenario: Two plans

- **WHEN** two accounts have one email address and different plans
- **THEN** the plan tells them apart

##### Example: The plan is shown

- **GIVEN** a queue of the personal account of a (Max 20x), b, and the team account of a (Team)
- **WHEN** the queue is shown, and as JSON
- **THEN** the text has `a@example.com (Max 20x)`, `a@example.com (Team)` and `b@example.com`, the JSON has the number and plan of each, and neither has an `organizationUuid`

#### Scenario: The same plan

- **WHEN** the plans are the same, or one that is needed is not known
- **THEN** the number tells them apart

##### Example: The number is shown

- **GIVEN** the accounts 1 and 3 with the email address of a and the plan Team
- **WHEN** their names are shown
- **THEN** they are `a@example.com (account 1)` and `a@example.com (account 3)`

---
### Requirement: A queue file without identities takes them over

A `queue.json` that was written without `organizationUuid` SHALL take it over from the account list at the next look, for every email address that one account has. When more than one account has it, the queue SHALL pause and say why, and SHALL NOT go on until the order was set again, also when only one account has it later.

#### Scenario: One account has the email address

- **WHEN** the next look finds one account for a stored email address
- **THEN** the queue goes on with its order, its limits and the reminders that were told

##### Example: Taken over

- **GIVEN** a stored queue of a and b without `organizationUuid`, in which a reminder about a was told
- **WHEN** cswap reports both with an `organizationUuid`
- **THEN** the queue runs, the reminder does not come again, and the file has both identities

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
