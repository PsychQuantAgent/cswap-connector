## MODIFIED Requirements

### Requirement: The user confirms going on without an answer in a dialog

When the queue after a call of `cswap_queue_change` can switch by itself, the tool SHALL ask the user in a dialog of the client. A queue can switch by itself when it is running and set to go on without an answer. No dialog is needed only when all of these hold: the queue could switch by itself before the call, the percentage at which it leaves an account is not lower, the accounts are the same or some of the same in the same order, and a queue that goes round once still does. The tool SHALL also ask when a call sets a paused queue to go on without an answer; `resume` then asks again. The dialog SHALL show the order, the account in use, the percentage, and that later switches are made without asking, in three lines. Only the user's yes there SHALL store the change. After a no, a closed dialog or no answer, nothing SHALL be changed. When the client cannot show a dialog, nothing SHALL be changed, and the answer SHALL say so and name the command with which the user can set it. No lock SHALL be held while the dialog is open. The yes SHALL count only for exactly this change and for the queue as it was then: the same accounts, order, rules and state, the same account in use, and no other change in between, not even one that was taken back. Otherwise nothing SHALL be changed. New usage does not matter. The yes SHALL count for one hour after the dialog was requested; after that nothing SHALL be changed. A dry run SHALL NOT ask. A new order that the queue makes itself after a reset SHALL NOT count as a change.

All this SHALL work with a client of protocol revision 2026-07-28, which repeats the call with the answer, and with an older one, which gets a request from the server.

#### Scenario: The user says yes

- **WHEN** Claude passes `goOnWithoutAnswer: true` and the user accepts the dialog
- **THEN** the queue goes on without an answer

##### Example: Accepted by both kinds of client

- **GIVEN** a queue of a and b that waits, and a client of each kind
- **WHEN** `rules` is called with `goOnWithoutAnswer: true` and the dialog is accepted
- **THEN** the dialog had, in three lines, the order and 98%, and the stored queue goes on

#### Scenario: The user says no

- **WHEN** the dialog is declined or closed
- **THEN** the queue is as before, and Claude is told which of the two it was

##### Example: Declined and closed

- **GIVEN** a queue of a and b that waits
- **WHEN** the dialog is declined once and closed once
- **THEN** both answers say that nothing was changed, and the queue still waits

#### Scenario: The client has no dialog

- **WHEN** the client did not say that it can ask the user, or it fails to
- **THEN** nothing is changed, and the answer names the command

##### Example: The command is named

- **GIVEN** a client without elicitation
- **WHEN** `rules` is called with `goOnWithoutAnswer: true` and `leaveAt: 95`
- **THEN** the answer is an error that names `queue rules --go-on --leave-at 95`, and the queue still waits

#### Scenario: The queue changes while the dialog is open

- **WHEN** another session changes the order, and then the user accepts
- **THEN** nothing is changed, because the user saw another order

##### Example: Another order in between

- **GIVEN** a dialog that shows the order a, b, c
- **WHEN** c is moved before b and the dialog is accepted after that
- **THEN** the queue has the order a, c, b and still waits

##### Example: The same text, but another percentage

- **GIVEN** a dialog for `leaveAt: 98.94`, which shows 98.9%
- **WHEN** the yes comes with a call for 98.86, which has the same text
- **THEN** nothing is changed

##### Example: Changed by hand meanwhile

- **GIVEN** a dialog about going on without an answer
- **WHEN** the queue is paused and resumed, or gets another percentage, or is stopped and set again, and the dialog is accepted after that
- **THEN** nothing is changed by the yes

#### Scenario: A lower percentage

- **WHEN** the queue goes on without an answer and `leaveAt` is lowered
- **THEN** the user is asked, and not when it is raised or when the queue waits

##### Example: From 98 to 90

- **GIVEN** a queue that goes on at 98%
- **WHEN** `rules` is called with `leaveAt: 90`, and in another try with `leaveAt: 100`
- **THEN** only the first one asks

#### Scenario: A paused queue goes on

- **WHEN** a queue that goes on without an answer was paused, and `resume` is called
- **THEN** the user is asked

##### Example: Resumed after a switch by hand

- **GIVEN** a queue that goes on without an answer, and that paused because the user switched by hand
- **WHEN** `resume` is called
- **THEN** the dialog has the order and the account in use, and the queue stays paused until the user accepts

##### Example: Resumed after three switches

- **GIVEN** a queue that goes on without an answer, and that paused after its third switch within an hour
- **WHEN** `resume` is called
- **THEN** the user is asked

#### Scenario: Other accounts or another order

- **WHEN** the queue goes on without an answer, and a call brings in an account or changes the order
- **THEN** the user is asked, also about a second account with an email address that is in the queue already

##### Example: Added, moved and set

- **GIVEN** a queue of a, b and c that goes on without an answer
- **WHEN** `add` names the second account of a, `move` puts c before b, or `set` names another account instead of c
- **THEN** each of them asks

##### Example: No longer once round

- **GIVEN** a queue that goes round once without asking
- **WHEN** a change would let it go round again and again
- **THEN** the user is asked

#### Scenario: Less than was agreed to

- **WHEN** an account is removed, the percentage is raised, or the queue is paused
- **THEN** the user is not asked

##### Example: Removed, raised and paused

- **GIVEN** a queue of a, b and c that goes on without an answer
- **WHEN** `remove` names b, `leaveAt` is raised, and `pause` is called
- **THEN** none of them asks

#### Scenario: Only the usage or a reset changes meanwhile

- **WHEN** an account resets or is used while the dialog is open, and then the user accepts
- **THEN** the change is made

##### Example: An account has reset

- **GIVEN** a dialog about going on without an answer, for the order a, b, c
- **WHEN** b resets and moves to the end, and the dialog is accepted after that
- **THEN** the queue goes on without an answer in the order a, c, b

#### Scenario: The yes comes late

- **WHEN** the user answers the dialog more than one hour after it was requested
- **THEN** nothing is changed, and Claude is told to ask again

##### Example: After an hour

- **GIVEN** a dialog about going on without an answer
- **WHEN** the yes comes after 59 minutes, and in another case after 61
- **THEN** the first is carried out, and the second changes nothing

##### Example: With both kinds of client

- **GIVEN** a client of each kind, and a server for which a yes counts for one second
- **WHEN** the yes comes after two seconds
- **THEN** both get the answer that nothing was changed and that the user has to be asked again, and the queue still waits
