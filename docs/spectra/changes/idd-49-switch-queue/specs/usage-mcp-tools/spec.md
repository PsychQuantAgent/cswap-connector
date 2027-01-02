## REMOVED Requirements

### Requirement: The user confirms going on without an answer in a dialog

**Reason**: It has another name and no questions any more.

**Migration**: "The user agrees in a dialog to what the queue does by itself".

## ADDED Requirements

### Requirement: The user agrees in a dialog to what the queue does by itself

When the queue after a call of `cswap_queue_change` can switch by itself, the tool SHALL ask the user in a dialog of the client. Every queue that runs can switch by itself. No dialog is needed only when all of these hold: the queue could switch by itself before the call, no account is left at another limit that the user has set for it, the default limit is not lower, the accounts are the same or some of the same in the same order, and a queue that goes round once still does. The dialog SHALL show the order, the account in use, the percentage, and that the queue switches by itself, in three lines. The first 45 characters of the first line SHALL say that the queue switches by itself and at which percentage, because a client can cut each line at the width of its window. Only the user's yes there SHALL store the change. After a no, a closed dialog or no answer, nothing SHALL be changed. When the client cannot show a dialog, nothing SHALL be changed, and the answer SHALL say so and name the command with which the user can set it. No lock SHALL be held while the dialog is open. The yes SHALL count only for exactly this change and for the queue as it was then: the same accounts, order, limits and state, the same account in use, and no other change in between, not even one that was taken back. Otherwise nothing SHALL be changed. New usage does not matter. The yes SHALL count for one hour after the dialog was requested; after that nothing SHALL be changed. A dry run SHALL NOT ask. A new order that the queue makes itself after a reset SHALL NOT count as a change.

All this SHALL work with a client of protocol revision 2026-07-28, which repeats the call with the answer, and with an older one, which gets a request from the server.

#### Scenario: The user says yes

- **WHEN** Claude passes `set` and the user accepts the dialog
- **THEN** the queue runs

##### Example: Accepted by both kinds of client

- **GIVEN** no queue, and a client of each kind
- **WHEN** `set` is called with a and b and the dialog is accepted
- **THEN** the dialog had, in three lines, the order and 98%, the latter in the first 45 characters, and the stored queue runs

#### Scenario: The user says no

- **WHEN** the dialog is declined or closed
- **THEN** the queue is as before, and Claude is told which of the two it was

##### Example: Declined and closed

- **GIVEN** a paused queue of a and b, and `resume`
- **WHEN** the dialog is declined once and closed once
- **THEN** both answers say that nothing was changed, and the queue is still paused

#### Scenario: The client has no dialog

- **WHEN** the client did not say that it can ask the user, or it fails to
- **THEN** nothing is changed, and the answer names the command

##### Example: The command is named

- **GIVEN** a client without elicitation
- **WHEN** `set` is called with a and b and `once: true`
- **THEN** the answer is an error that names `queue set`, both accounts and `--once`, and there is no queue

#### Scenario: The queue changes while the dialog is open

- **WHEN** another session changes the order, and then the user accepts
- **THEN** nothing is changed, because the user saw another order

##### Example: Another order in between

- **GIVEN** a dialog for `resume` that shows the order a, b, c
- **WHEN** c is moved before b and the dialog is accepted after that
- **THEN** the queue has the order a, c, b and is still paused

##### Example: The same text, but another percentage

- **GIVEN** a dialog for a default limit of 98.94, which shows 98.9%
- **WHEN** the yes comes with a call for 98.86, which has the same text
- **THEN** nothing is changed

##### Example: Changed by hand meanwhile

- **GIVEN** a dialog about a lower default limit
- **WHEN** the queue is paused and resumed, or gets another percentage, or is stopped and set again, and the dialog is accepted after that
- **THEN** nothing is changed by the yes

#### Scenario: A lower percentage

- **WHEN** the queue runs and the default limit is lowered
- **THEN** the user is asked, and not when it is raised or when the queue is paused

##### Example: From 98 to 90

- **GIVEN** a queue that runs with a default limit of 98%
- **WHEN** `defaultLimit` is called with `limitAt: 90`, and in another try with `limitAt: 100`
- **THEN** only the first one asks

#### Scenario: A paused queue goes on

- **WHEN** a queue was paused, and `resume` is called
- **THEN** the user is asked

##### Example: Resumed after a switch by hand

- **GIVEN** a queue that paused because the user switched by hand
- **WHEN** `resume` is called
- **THEN** the dialog has the order and the account in use, and the queue stays paused until the user accepts

##### Example: Resumed after three switches

- **GIVEN** a queue that paused after its third switch within an hour
- **WHEN** `resume` is called
- **THEN** the user is asked

#### Scenario: Other accounts or another order

- **WHEN** the queue runs, and a call brings in an account or changes the order
- **THEN** the user is asked, also about a second account with an email address that is in the queue already

##### Example: Added, moved and set

- **GIVEN** a queue of a, b and c that runs
- **WHEN** `add` names the second account of a, `move` puts c before b, or `set` names another account instead of c
- **THEN** each of them asks

##### Example: No longer once round

- **GIVEN** a queue that goes round once
- **WHEN** a change would let it go round again and again
- **THEN** the user is asked

#### Scenario: Less than was agreed to

- **WHEN** an account is removed, the percentage is raised, or the queue is paused
- **THEN** the user is not asked

##### Example: Removed, raised and paused

- **GIVEN** a queue of a, b and c that runs
- **WHEN** `remove` names b, the default limit is raised, and `pause` is called
- **THEN** none of them asks

#### Scenario: Only the usage or a reset changes meanwhile

- **WHEN** an account resets or is used while the dialog is open, and then the user accepts
- **THEN** the change is made

##### Example: An account has reset

- **GIVEN** a dialog for `resume`, for the order a, b, c
- **WHEN** b resets and moves to the end, and the dialog is accepted after that
- **THEN** the queue runs in the order a, c, b

#### Scenario: The yes comes late

- **WHEN** the user answers the dialog more than one hour after it was requested
- **THEN** nothing is changed, and Claude is told to ask again

##### Example: After an hour

- **GIVEN** a dialog for `resume`
- **WHEN** the yes comes after 59 minutes, and in another case after 61
- **THEN** the first is carried out, and the second changes nothing

##### Example: With both kinds of client

- **GIVEN** a client of each kind, and a server for which a yes counts for one second
- **WHEN** the yes comes after two seconds
- **THEN** both get the answer that nothing was changed and that the user has to be asked again, and the queue is still paused

## MODIFIED Requirements

### Requirement: cswap_queue shows the queue

`cswap_queue` SHALL return the text of `queue show` first and the same facts as JSON after it. The JSON SHALL have the number and the plan of each account, the time at which the usage was read, and the last switches. The description of the tool SHALL say that it changes no setting and switches nothing. A cswap that cannot be read SHALL NOT be an error of the tool.

#### Scenario: The queue is looked at

- **WHEN** Claude calls `cswap_queue`
- **THEN** it gets a text that the user can read, and JSON

##### Example: Text first, then JSON

- **GIVEN** a queue of a and b
- **WHEN** `cswap_queue` is called
- **THEN** the first text lists both accounts with the next one, and the second is JSON with `accounts`, `defaultLimit` and `next`

##### Example: The last switches

- **GIVEN** a switch from a to b that was made with `queue switch`
- **WHEN** `cswap_queue` is called
- **THEN** `lastSwitches` in the JSON has its time, a and b

### Requirement: cswap_queue_change does what the command does

`cswap_queue_change` SHALL take one of the actions `set`, `add`, `remove`, `move`, `skip`, `limit`, `defaultLimit`, `remind`, `undo`, `pause`, `resume` and `stop`, and `dryRun` for the first nine. It SHALL use the code and the lock of the command, and SHALL return the queue before and after. The same call twice can change the queue twice, so the tool SHALL NOT be marked as idempotent. Input that does not fit, also a parameter that is `null` or a number of any size, SHALL be an error of the tool with one sentence that says what is wrong. The answer to `set` and `resume` SHALL say in plain words that the queue switches by itself, and at which percentage. The action `rules` of earlier versions SHALL be refused with what takes its place.

#### Scenario: An account is moved

- **WHEN** Claude passes `move` with an account and a position
- **THEN** the answer shows both orders, and no account is switched

##### Example: Moved to the second place

- **GIVEN** a queue of a, b and c
- **WHEN** `move` is called with c and position 2
- **THEN** the answer shows a, b, c before and a, c, b after, and cswap got no `switch`

#### Scenario: Wrong input

- **WHEN** a parameter is missing, unknown or belongs to another action
- **THEN** the tool returns an error with one sentence, and nothing is stored

##### Example: Move without a position

- **GIVEN** a queue of a and b
- **WHEN** `move` is called without a position
- **THEN** `isError` is true, the text names `position`, and the order is the same

##### Example: A place far outside the list

- **GIVEN** a queue of three accounts
- **WHEN** `move` is called with the smallest whole number, -1, 0, 4 and the largest whole number
- **THEN** each answer says that the place must be from 1 to 3, and the server goes on

##### Example: An empty value

- **GIVEN** a queue of a, b and c
- **WHEN** `add` is called with `position: null`, `defaultLimit` with `limitAt: null`, or `set` with `dryRun: null`
- **THEN** each is an error, and nothing is stored

#### Scenario: The queue switches by itself

- **WHEN** Claude passes `set` or `resume`
- **THEN** the answer says that the queue switches by itself from now on

##### Example: Said in plain words

- **GIVEN** no queue
- **WHEN** `set` is called with a and b and `dryRun: true`
- **THEN** the answer says that the queue switches by itself at 98%, and nothing is stored

##### Example: The percentage is named

- **GIVEN** a paused queue with a default limit of 98%, and one with 100%
- **WHEN** `resume` is called and agreed to
- **THEN** the answer names 98%, or the limit itself

##### Example: What is gone

- **GIVEN** a queue of a and b
- **WHEN** `rules` is called with `goOnWithoutAnswer: true`, `askAt: 70` or `leaveAt: 95`
- **THEN** each is an error that names `defaultLimit` and `remind`, and nothing is stored

#### Scenario: A reminder

- **WHEN** Claude passes `remind`
- **THEN** the reminder is stored without a dialog, and the limit stays

##### Example: Set and removed

- **GIVEN** a queue of a and b that runs
- **WHEN** `remind` is called with a and `remindAt: [90, 80]`, and then with a and `noReminder: true`
- **THEN** a has a reminder at 80% and 90%, then none, and no dialog came

##### Example: A reminder without a time

- **GIVEN** a queue of a and b
- **WHEN** `remind` is called with a alone, with `remindAt: []`, with `remindAt: [0]`, and with both `remindAt: [80]` and `noReminder: true`
- **THEN** each is an error, and nothing is stored

#### Scenario: A limit, a skip and the way back

- **WHEN** Claude passes `limit`, `skip` or `undo`
- **THEN** the answer shows the queue before and after, and no account is switched

##### Example: All three

- **GIVEN** a paused queue of a, b and c
- **WHEN** `limit` is called with b, `limitAt: 85`, `lastDayAt: 95`, then `skip` with c, then `undo`
- **THEN** b has a limit of 85% and 95%, c is skipped and then not any more, and cswap got no `switch`

##### Example: A limit without a number

- **GIVEN** a queue of a and b
- **WHEN** `limit` is called with b alone, and with both `limitAt: 85` and `noLimit: true`
- **THEN** each is an error that names `limitAt`, and nothing is stored
