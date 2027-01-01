## MODIFIED Requirements

### Requirement: What is shown names the limit

`queue show` and `cswap_queue` SHALL show for each account with a limit the step that holds now, when it rises and to what, and whether it is for this week only. The text of an account that rests SHALL have the limit that holds when it is back instead, or the one that holds now when that time is not known. A skipped account SHALL be shown with the end of the skip. Limits of accounts that have no line of their own SHALL be named below, also when there is no queue or it has ended. For the account that a `switch-at` leaves, it SHALL say that its limit does not count. The lines of a queue that has ended SHALL name no limit, no skip and no next account.

#### Scenario: A queue with limits

- **WHEN** the queue is shown
- **THEN** each account with a limit has it beside or below its bar

##### Example: Now and later

- **GIVEN** b at 40% with a limit of 85% and 95% on the last day, and c skipped
- **WHEN** the queue is shown as text and as JSON
- **THEN** the line of b has "until 85%", the text below it "95% from" with the time, that of c "skipped" and "back" with the time, and the JSON has the same facts

##### Example: Only this week, then another one

- **GIVEN** b with a limit of 100% for this week and a lasting one of 85%
- **WHEN** the queue is shown, and again after b was skipped
- **THEN** the text below b says that the limit is only for this week and that 85% comes then, and while b rests its line has "until 85%"

##### Example: Without a time

- **GIVEN** b with a limit of 85%, which cswap does not list any more
- **WHEN** the queue is shown
- **THEN** the line of b has "not in cswap any more" and "until 85%"

#### Scenario: An ended queue is shown

- **WHEN** a queue that goes round once has ended with more than one account left
- **THEN** its lines say nothing about limits

##### Example: After a switch by hand

- **GIVEN** a, b and c, a limit of 60% for a for this week, b skipped, and an end by a switch by hand to c
- **WHEN** the resets of a and b move by 2 days, and the queue is shown as text and as JSON
- **THEN** neither has a limit, a skip or a next account
