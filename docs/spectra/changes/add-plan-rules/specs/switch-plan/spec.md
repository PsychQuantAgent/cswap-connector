## MODIFIED Requirements

### Requirement: Each account has a leave condition

An account with a given percentage SHALL be left at exactly that usage. An account with a given time SHALL be left at that time, or earlier at 99, and from one hour before its 7-day reset at 100 instead. An account without `--at` SHALL follow the rule set of the plan. The reset time for the last hour SHALL come from the reading that decides; when it is unknown, the limit is 99. No `--at` and `--at 99` SHALL be stored and shown differently. A rule SHALL hold only while its account is in use.

#### Scenario: Last hour before the weekly reset

- **WHEN** an account without `--at` is at 99 under `use-what-expires-first`
- **THEN** it is left 61 minutes before its 7-day reset, and kept 59 minutes before it
- **WHEN** it reaches 100 in that hour
- **THEN** it is left

#### Scenario: Given percentage

- **WHEN** an account has `--at 95`, and its 7-day window resets while it is in use at 50
- **THEN** it stays in use until it reaches 95

## ADDED Requirements

### Requirement: Named rule sets

A plan SHALL accept `--rules use-what-expires-first`, the default, and `--rules use-everything-up`. Under the first, an account without `--at` SHALL be left at 99, and from one hour before its 7-day reset at 100 instead. Under the second, it SHALL be left at 100. Under both, it SHALL be left at its 7-day reset at the latest, and an account without a given percentage SHALL count as full from 99 when it would be taken.

#### Scenario: Use everything up

- **WHEN** the account in use reaches 99 under `use-everything-up`
- **THEN** it stays in use until 100 or its reset
- **WHEN** the next account is at 99
- **THEN** it is passed over

### Requirement: An account is left at its own reset

The plan SHALL store the 7-day reset time of the account in use while that time is ahead, and SHALL leave the account at the first reading at or after it. A reset time that moves before it has passed SHALL be followed. When it is unknown, the first reading that has one SHALL set it. A reset before the account was taken SHALL NOT count. While no other account can be taken, the plan SHALL stay on the account in use, also at its reset.

#### Scenario: Reset below the limit

- **WHEN** the account in use reaches its reset at 50
- **THEN** the plan switches once to the next free account

#### Scenario: Limit before the reset

- **WHEN** the account in use meets its limit and is left before its reset
- **THEN** its reset later causes no switch

#### Scenario: Reset during sleep

- **WHEN** the reset passes while the Mac sleeps or cswap cannot be read
- **THEN** the plan decides at the next reading, on the state shown then

#### Scenario: All others are full

- **WHEN** the account in use resets and every other account is full
- **THEN** the plan stays, and switches when one of them is free

### Requirement: The user chooses what a reset before the turn does

Each `--account` SHALL accept `--after-reset keep` or `--after-reset end`. An account with `end` that has reset before its turn SHALL be taken after the unused accounts that were not moved; several moved accounts SHALL follow the order of their resets. Every other account SHALL keep its place.

#### Scenario: Moved to the end

- **GIVEN** the plan a, b, c with `end` for b
- **WHEN** b resets while a is in use, and a is then left
- **THEN** the plan switches to c

### Requirement: A dry run shows what the user needs to decide

`--dry-run` SHALL show the end time, the rule set, and for each account its usage, 7-day reset, leave condition and choice after a reset. It SHALL list, with their reset times, the accounts without a choice that will or may reset before their turn. It SHALL show what each account can lose at most, and another order when that can save more quota. It SHALL show the result of each route R1 to R10 for this plan, and what the plan does not cover. Comparisons SHALL use only reported usage and reset times.

#### Scenario: Reset before the turn

- **GIVEN** the plan a, b, c, and c resets before a must be left
- **WHEN** no choice is given for c
- **THEN** c is listed with its reset time as a question for the user

### Requirement: A better order is only asked about

The program SHALL NOT change the accounts or the order of a plan. When an unused account without a choice has reset and its new window is reported, the watcher SHALL compare the confirmed order with one by the soonest reset, once per reset. If that one can save more quota, it SHALL store one question that shows both orders and what each can lose. The plan SHALL go on unchanged.

#### Scenario: No answer

- **WHEN** a question is stored and the user does not answer it
- **THEN** the plan goes on in the confirmed order and the same reset raises no second question

### Requirement: An agreed plan replaces the running one in one step

With `--replace`, a plan SHALL take the place of the running plan. It SHALL start with the account in use and SHALL NOT contain another account that the running plan, or one that it replaced, has used. If the new plan is refused or cannot be registered, the running plan SHALL go on from where it was, and the message SHALL say so. Two watchers SHALL NOT run at the same time.

#### Scenario: launchd refuses the new plan

- **WHEN** the new plan cannot be started
- **THEN** the old plan is started again with its progress, and the command exits 9

#### Scenario: A switch is in progress

- **WHEN** the running plan has started a switch and not stored its result
- **THEN** it is not replaced
