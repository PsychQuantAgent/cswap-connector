## MODIFIED Requirements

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
