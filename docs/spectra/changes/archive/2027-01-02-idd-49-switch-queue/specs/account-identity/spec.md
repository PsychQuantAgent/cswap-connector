## MODIFIED Requirements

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
