# account-login Specification

## Purpose

TBD - created by archiving change 'idd-34-account-logins'. Update Purpose after archive.

## Requirements

### Requirement: The state of a login is shown

An account needs a login when cswap reports `relogin_required` for it. Its login ends soon when cswap names an end that is not over and at most 3 days away. `token_expired` and an end that is over SHALL be no reason to ask for a login, because cswap tries again by itself and the end is only a guide. The accounts block and `cswap_usage` SHALL say "sign in again" with `cswap login <number>` in the first case, and the date in the second, except for an account that is disabled in cswap. The JSON of `cswap_usage` SHALL have the end as cswap reports it.

#### Scenario: The block

- **WHEN** an account needs a login, or its login ends soon
- **THEN** its line says so

##### Example: Each state

- **GIVEN** accounts with `relogin_required`, with `token_expired`, with an end in 2 days, in 4 days, and an hour ago, and a disabled one with `relogin_required`
- **WHEN** the block is rendered
- **THEN** only the first line has `cswap login 1`, and only the one with 2 days has "login ends"

---
### Requirement: An account that needs a login is passed over

The queue SHALL NOT offer an account that needs a login, and the account SHALL keep its place. Everywhere a reason is given, the login SHALL be the reason, and in the drawing the account SHALL rest without a time. `queue switch` SHALL refuse it and SHALL name `cswap login <number>`. Once cswap can read it again, the account SHALL be offered as before.

#### Scenario: The next account needs a login

- **WHEN** the next account of the queue needs a login
- **THEN** the one after it is offered

##### Example: Passed over and back

- **GIVEN** a queue of a, b and c, and b needs a login
- **WHEN** the queue is shown, b is named for a switch, and then b is signed in
- **THEN** c is next and b rests as `2nd`, the switch is refused with `cswap login 2`, and then b is next

---
### Requirement: The user is reminded of logins at a break

While a queue runs, the user SHALL be reminded at a break of each account of the queue that needs a login or whose login ends soon, other than the one in use. All of them SHALL be in one line, in the order of the queue, each with `cswap login <number>`. The line SHALL come at most once every 12 hours when one of them is the account that would be next, and otherwise at most once a day. It SHALL stop when no account needs it, and the next case after that SHALL be told at once, also when another line came at the break that saw the login. A reading in which cswap could not ask for the usage says nothing about the login. When a question or another line is due at this break, that one SHALL come first. A question about going to an account whose login ends soon SHALL say so, each time.

An account that is disabled in cswap or not in the queue SHALL NOT be a reason for a reminder. The reminder SHALL need no read of cswap of its own. It SHALL sign in nobody and switch nothing.

#### Scenario: A login is needed

- **WHEN** a break comes while an account of the queue needs a login
- **THEN** the user sees one line, and the next one after the time that fits its place

##### Example: The next account

- **GIVEN** a queue of a, b and c, and b needs a login
- **WHEN** breaks come now, after 11 hours and after 12 hours
- **THEN** the first and the last show the line with `cswap login 2`

##### Example: A later account

- **GIVEN** the same, but c needs the login
- **WHEN** breaks come now, after 12 hours and after 24 hours
- **THEN** the first and the last show the line with `cswap login 3`

##### Example: Two in one line

- **GIVEN** the login of c has expired, and that of b ends in 2 days
- **WHEN** a break comes
- **THEN** one line names b with the date and then c

##### Example: Nothing to remind of

- **GIVEN** an account that needs a login and is disabled, or not in the queue, or in use, or in a queue that is paused
- **WHEN** a break comes
- **THEN** no line comes

##### Example: Signed in, and expired again

- **GIVEN** the line about b was shown
- **WHEN** b is signed in, a look sees it, and an hour later b needs a login again
- **THEN** the line comes again at once

##### Example: With the question

- **GIVEN** a at 81%, and b whose login ends in 2 days
- **WHEN** breaks come now and 15 minutes later
- **THEN** the first shows the question about b with the end of its login, and the second the reminder

##### Example: cswap could not ask for a while

- **GIVEN** the line about b was shown
- **WHEN** the next list has no usage for b, and the one after that says again that b needs a login
- **THEN** the line comes again only after 12 hours

##### Example: Signed in meanwhile, while a question was asked

- **GIVEN** the line about b was shown
- **WHEN** b is signed in, the next break brings a question about a, and an hour later b needs a login again
- **THEN** the line comes at once

---
### Requirement: A switch-at names the login

While `switch-at` waits because its target needs a login, its log, its dry run and its last line SHALL name the login as the reason. For a registered one, Claude SHALL be told at the start of a session, with the command that the user has to run.

#### Scenario: The target needs a login

- **WHEN** the account to leave has reached its percentage, and the target needs a login
- **THEN** nothing is switched, and the reason is the login

##### Example: Waiting and giving up

- **GIVEN** a at 99%, and b that needs a login until the end time
- **WHEN** `switch-at --from a --to b --at 95` runs
- **THEN** it logs that it waits until b is signed in again, and ends with "while b@example.com had to be signed in again"

##### Example: A registered one

- **GIVEN** the same with `--background`
- **WHEN** a session starts
- **THEN** Claude is told that b has to be signed in again before that, with `cswap login 2`

---
### Requirement: The skill reads the login state first

Before Claude proposes an account, sets up a queue or runs a switch, the `cswap-switch` skill SHALL have it read the state of the login, and say so first when that is not certain. Claude SHALL give the user the command for a terminal of its own, SHALL NOT run it, and SHALL NOT ask for or handle a password or the code. When the user comes back from it, Claude SHALL check the state once.

#### Scenario: The skill is read

- **WHEN** the text of the skill is read
- **THEN** it has the steps for a login

##### Example: The section about logins

- **GIVEN** the skill of the plugin
- **WHEN** its section "Logins" is read
- **THEN** it has `cswap login <number>`, "a terminal of its own", "Never run it yourself", and "check once"
