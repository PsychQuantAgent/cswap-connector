## MODIFIED Requirements

### Requirement: Sessions stopped by the account that was left go on

When the weekly or 5-hour limit stops a main session, the StopFailure hook SHALL start one waiting process for it. When a notice names the same window with the same reset, up to 60 seconds apart, and the stop was at most two minutes after the switch, this process SHALL send one message to its own session, at a random time 2 to 7 minutes after it has seen the notice. The message SHALL have the content of the notice and say that the session was stopped by that limit and can continue the interrupted task, and that stopped agents need a message from it. No other session SHALL get a message.

When another switch follows before the message is sent, the message SHALL name the account that is in use then as the one to go on with. While the account whose limit stopped the session is in use again, no message SHALL be sent.

The process SHALL end without a message when the session gets a prompt, is stopped again, or has ended, when another session starts in its process, or one minute before the limit resets. This SHALL also hold for a prompt or a stop that comes right before the message: nothing that they have changed SHALL be written over.

After the message has arrived, the start with which Claude Code continues the task by itself at the reset SHALL be blocked once, with a reason that the user sees. It SHALL NOT be blocked in a session that got no message, or that was stopped again after it. A prompt with the same words more than a minute before the reset SHALL NOT be blocked.

When a message was sent but did not arrive, Claude SHALL be told with the next prompt, also when there is no notice to give.

#### Scenario: The reset comes after the message

- **WHEN** the message has started a session again, and the limit of the old account resets two days later
- **THEN** Claude Code does not start the task a second time

#### Scenario: Two sessions, one stopped

- **WHEN** the limit has stopped one of two sessions, the other is idle, and `switch-at` switches
- **THEN** the stopped one gets one message, and the idle one gets none

#### Scenario: A second switch before the message

- **WHEN** A is left for B and two minutes later B for C, and the message to a session that A stopped is sent after that
- **THEN** it says that the session was stopped by the limit of A and can go on with C

##### Example: The account in use now is named

- **GIVEN** a session that a stopped, a notice of the switch from a to b, and two minutes later one from b to c
- **WHEN** the message is sent
- **THEN** it says that the session was stopped by the limit of a and can go on with c, and it does not name b

#### Scenario: Another account with the same reset

- **WHEN** a session is stopped ten minutes after the switch by the new account, which resets at the same time as the old one
- **THEN** the notice of that switch does not wake it

#### Scenario: The user was faster

- **WHEN** the user writes to the stopped session a minute after the switch
- **THEN** it gets the notice with that prompt, and no message later

#### Scenario: The message does not arrive

- **WHEN** a message was sent, but the session did not get it, and the user writes the next prompt
- **THEN** Claude is told that the plugin could not wake the session

#### Scenario: The session goes on by itself

- **WHEN** the session gets a prompt or is stopped again while it is waited for
- **THEN** the old wait ends without a message

##### Example: At the last moment

- **GIVEN** a wait that has just decided to send its message
- **WHEN** the prompt of the user removes it, or another stop replaces it, before the message is sent
- **THEN** no message is sent, and what the other one has written is there

---
### Requirement: Hook input and token stay private

The input of a hook, the text of a prompt and the token of the session's inbox SHALL NOT be in the arguments or the environment of any process that the plugin starts, and SHALL NOT be stored or logged. There is one exception: the program that takes the place of the wrapper in the process of the hook gets the token in its environment, as the wrapper got it from Claude Code, and SHALL remove it before it starts anything. The program SHALL get the input of the hook unchanged.

#### Scenario: A notice after a tool call with a secret

- **WHEN** tool calls finish, there is a new notice, and the result of a tool holds a secret
- **THEN** the only argument of the program is `switch-notice`, and its input is byte for byte the input of the hook

---
### Requirement: The hook after tool calls costs almost nothing

When there is no notice, or this reader has got it, the wrapper SHALL end without starting any program. It looks at the first 4,000 characters of the input, which hold everything before the tool calls unless a path is very long; when they do not, it SHALL start the program, which decides the same.

#### Scenario: No notice

- **WHEN** tool calls finish and there is no notice
- **THEN** no program is started besides the wrapper itself
