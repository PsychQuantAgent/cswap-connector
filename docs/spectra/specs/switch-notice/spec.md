# switch-notice Specification

## Purpose

Running sessions learn that the program has changed the account, and sessions that the limit of the old account stopped go on.

## Requirements

### Requirement: Every switch of switch-at gives one notice

When the program ran `cswap switch` and the new account is active, it SHALL store one notice in the data directory of the plugin, in one step, in place of the last one. It SHALL hold the account that was left, the new one, the reason, the usage of the new one that was read before the switch, the time, and the current resets of both windows of the account that was left. The reason SHALL be one of three: its usage, its limit, or that the user agreed to the switch. A notice that cannot be stored SHALL give one line in the log and SHALL NOT change the result of the switch. Writing and reading a notice SHALL NOT use the network or run cswap.

#### Scenario: A switch that did not work

- **WHEN** `cswap switch` was run and the old account is still active
- **THEN** there is no notice

#### Scenario: A crash during a switch of the queue

- **WHEN** a look finds that the last switch has worked, although the program did not get to note it
- **THEN** the notice is stored then, with the time of the switch

##### Example: The notice comes with the next look

- **GIVEN** the program ended after `cswap switch` to b and before it stored the result
- **WHEN** the next look sees b in use
- **THEN** there is one notice, and its time is that of the switch

---
### Requirement: Working sessions and agents are told once

After its next tool calls, a session SHALL get the text of the notice as additional context, and so SHALL each of its agents, each once. An agent that was started after the switch SHALL NOT get it. The text SHALL say from which account to which, when, why, how much of the new one was used, and that nothing needs to be done. In a session that has started agents, it SHALL also say that an agent that the limit stopped goes on only after a message from this session.

#### Scenario: A session with one agent

- **WHEN** a switch happens while a session and its agent both call tools
- **THEN** each of them gets the text after its next tool calls, and not again

---
### Requirement: Idle sessions are told with the next prompt

A session that has not got the notice SHALL get it with its next prompt. It SHALL NOT be woken for it.

#### Scenario: Next prompt

- **WHEN** a session was idle during the switch and the user writes to it an hour later
- **THEN** Claude gets the text with that prompt, and no turn was started before

---
### Requirement: Nobody is told late or twice

A session start that showed the new account as active SHALL count as told. Five hours after the switch the notice SHALL NOT be given to anyone any more. An old or broken file, a directory that cannot be written and a missing program SHALL give no output and no error.

#### Scenario: New session

- **WHEN** a session starts after the switch and its accounts block shows the new account
- **THEN** it does not get the notice

#### Scenario: Broken file

- **WHEN** the stored notice cannot be read
- **THEN** the hook prints nothing, exits 0, and removes the file

---
### Requirement: The hook after tool calls costs almost nothing

When there is no notice, or this reader has got it, the wrapper SHALL end without starting any program. It looks at the first 4,000 characters of the input, which hold everything before the tool calls unless a path is very long; when they do not, it SHALL start the program, which decides the same.

#### Scenario: No notice

- **WHEN** tool calls finish and there is no notice
- **THEN** no program is started besides the wrapper itself

---
### Requirement: Hook input and token stay private

The input of a hook, the text of a prompt and the token of the session's inbox SHALL NOT be in the arguments or the environment of any process that the plugin starts, and SHALL NOT be stored or logged. There is one exception: the program that takes the place of the wrapper in the process of the hook gets the token in its environment, as the wrapper got it from Claude Code, and SHALL remove it before it starts anything. The program SHALL get the input of the hook unchanged.

#### Scenario: A notice after a tool call with a secret

- **WHEN** tool calls finish, there is a new notice, and the result of a tool holds a secret
- **THEN** the only argument of the program is `switch-notice`, and its input is byte for byte the input of the hook

---
### Requirement: Sessions stopped by the account that was left go on

When the weekly or 5-hour limit stops a main session, the StopFailure hook SHALL start one waiting process for it. When a notice names the same window with the same reset, up to 60 seconds apart, and the stop was at most two minutes after the switch, this process SHALL send one message to its own session, at a random time 2 to 7 minutes after it has seen the notice. The message SHALL have the content of the notice and say that the session was stopped by that limit and can continue the interrupted task, and that stopped agents need a message from it. No other session SHALL get a message.

When another switch follows before the message is sent, the message SHALL name the account that is in use then as the one to go on with. While the account whose limit stopped the session is in use again, no message SHALL be sent.

The process SHALL end without a message when the session gets a prompt, is stopped again, or has ended, when another session starts in its process, or one minute before the limit resets. This SHALL also hold for a prompt or a stop that comes right before the message: nothing that they have changed SHALL be written over. A hook SHALL wait for that at most 1 second, and then goes on, because its own time is short.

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
### Requirement: A proposal from before the switch is dropped

A recorded proposal SHALL be dropped when it was made before a switch by the program, or less than two minutes after it.

#### Scenario: Proposed, then switched

- **WHEN** a limit stops a session, an account is proposed, and the queue switches before the next prompt
- **THEN** Claude gets the notice with that prompt and no proposal

##### Example: Before, just after and long after

- **GIVEN** three proposals, made 10 minutes before a switch, 1 minute after it and 10 minutes after it
- **WHEN** the next prompt comes
- **THEN** only the last one is still there
