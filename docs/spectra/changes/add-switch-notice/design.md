## Context

A switch changes the login for all sessions of this Mac. Sessions use the new login after about 30 seconds. A session that a limit stopped does not try again by itself before the reset. Agents of a session (subagents and teammates) that a limit stopped are reported to that session as failed, and go on when it sends them a message.

Facts about Claude Code are from its documentation (hooks, cross-session messaging, subagents, agent teams), and were checked with 2.1.358.

## Goals / Non-Goals

**Goals:**

- Claude knows which account is in use and why, without a question to the user.
- Work that a limit stopped goes on after the switch.
- No cost that a session can notice.

**Non-Goals:**

- Waking idle sessions that no limit stopped.
- Messages to agents. Their session does that.
- Switches that the user makes with `cswap switch`.

## Decisions

### `current` is a link to the folder of the last notice

The folder holds the notice and one empty file for each reader that has seen it. A new notice gets a new folder, and renaming the link replaces the old notice and its marks in one step. So a reader is told once without a lock, and the wrapper needs nothing but file tests. A mark is made before the text is returned. Without a mark nothing is returned, because the same text would come again after every tool call.

### Working sessions are told after a batch of tool calls

`PostToolBatch` runs once after all tool calls of one step, before the next request, and takes `additionalContext`. `PostToolUse` would run once per call. The hook runs in every session, so the wrapper decides at its first lines: without a notice, one file test and the end. With a notice it reads the start of the input with a builtin of the shell, because only the input says whether the hook runs in an agent, and tests for the mark. The program starts once per reader. The hook is declared with `args`, so Claude Code starts the script without another shell.

### Input and token never go into arguments or an environment

The input of the hook holds tool calls and their results. Every user of the Mac can read the arguments of a process, and what is in its environment goes on to everything it starts. So the wrapper gives the program the part it has read and then the rest as input, and the variables that hold the part are not exported. The program removes the token of the session's inbox from its environment, and the waiting process gets it as input. The wrapper keeps the token from the tools it runs.

### A session and each of its agents are told

An agent has a context of its own and does not see what its session was told. So the mark has the session id and, in an agent, its id. An agent that was started after the switch is left out: its log is newer than the notice.

### Five hours

After five hours the 5-hour window of the new account is another one, so the usage in the text says nothing any more. The first reader after that removes the notice.

### A session that shows the new account is not told

At a session start the accounts block shows the account in use. If that is the new one, the notice counts as seen. It does not count as seen if cswap could not be read, or if the block was read just before the switch.

### A stopped session is told through its own inbox

The output of a StopFailure hook is ignored, so it cannot make Claude go on. Two ways are documented to start a turn in a session without its user:

- A hook with `asyncRewake` starts a turn when it ends with exit code 2. It cannot be started by the stop. It would have to be started by an earlier event and wait in every open session, all the time.
- A script or hook can post to the inbox socket of its own session, with a token that Claude Code gives to the hooks of that session. The StopFailure hook can start a process that does this later. So only a session that is really stopped has a waiting process. This way was chosen.

The process posts only to the session whose hook started it. The message starts a turn like a prompt, but Claude is told that it is not from the user, so it cannot approve anything. All settings about such messages keep their effect: with `crossSessionInbound` set to `refuse` or `hold` the session is not woken.

The documentation describes the socket and the token, but not the form of the message. The form is the one that Claude Code itself shows in its debug log. A later version can change it. So the arrival is checked: the message goes through the prompt hook like every prompt, and that hook notes the arrival in the file of the stopped session. If the file says that a message was sent, but not that it arrived, when the user writes the next prompt, Claude is told that waking failed.

On macOS Claude Code accepts the token only from a process that has ended. So the waiting process ends right after it has sent the message, and does not wait for an answer.

### A session was stopped by the account that was left if window and reset are the same

The text of the error names the limit and its reset, as for `LimitErrors`. The notice has the current resets of both windows of the account that was left, whatever the reason for the switch was: a plan leaves at 99%, and a session can have been stopped just before. The stop may be at most two minutes later than the switch, because sessions go on with the old login for a while. A later one belongs to another account with the same reset.

### Two to seven minutes after the switch

In the first two minutes sessions can still have the old login. After that the sessions are spread at random over five minutes: each one sends its whole conversation again, and together they would load the new account at one moment. Five minutes are short next to a wait until the reset, and with ten stopped sessions there is one about every 30 seconds.

### Claude Code's own start at the reset is blocked once

While a limit stops it, Claude Code waits, and starts the task by itself after the reset. A prompt of the user ends this wait. A message in the inbox does not, as a test with 2.1.358 showed: the task was started by the message, and again after the reset.

Claude Code's own start goes through the prompt hook, which can block it. The hook does this once, only if a message of this plugin has arrived since the last stop, and only from the reset of that limit on, at most a minute early. The same words before that are from the user. Every new stop by any limit removes the note, so that a later wait of Claude Code works as always. The user sees the reason, and below it a line of Claude Code that asks for a prompt to continue. The reason says that nothing needs to be done, because that line cannot be changed.

The input of the hook has no field that tells this start from other prompts, so it is recognised by its first sentence. If a later version words it differently, the task is started again at the reset. That text tells Claude not to repeat finished work, so the cost is one short turn.

### The waiting process sleeps and looks at files

A second switch can happen before the message is sent. The message then names the account that is in use when it is sent, and still the one whose limit stopped the session. If that one is in use again, the process waits for the next switch.

Every 30 seconds it reads the file of its session and the notice, and checks that Claude Code still runs. This is precise enough next to a delay of minutes and needs no event handling. It ends when

- the session gets any prompt, also from a finished agent or a scheduled task,
- a session starts in the same process, for example after `/clear`,
- the session is stopped again: a new process takes its place, recognised by its id,
- Claude Code has ended,
- the reset is less than a minute away. Claude Code can go on by itself then, and two starts of the same task must not happen.

The file is named after the process of Claude Code, not after the session, because `/clear` gives the same process another session.

### Agents are left to their session

StopFailure also runs when the limit stops an agent, with its id, but an agent has no inbox of its own. Claude Code reports to the session that an agent failed because of the limit, and its documentation says to send the agent a message when the limit is gone. The session can be stopped itself at that time. So the text for a session that has started agents says that a stopped one goes on only after a message.

### Manual switches are left out

cswap records the account in use in a file of its own, which changes at each switch, and also when an alias, a threshold or the order changes. The file is not part of the interface that cswap documents, and this plugin uses only that one. A notice from it would also have no reason, no usage and no reset, so stopped sessions could not be recognised.

## Risks / Trade-offs

- [Claude Code changes the form of the message] → Stopped sessions are not woken; the next prompt says so. The other parts do not depend on it.
- [A session runs with another `CLAUDE_CONFIG_DIR`, as with `cswap run`] → It has another data directory and gets no notice, which is right: the switch does not change its login.
- [Two accounts have the same reset, and the limits of both stop sessions within two minutes of the switch] → Known, not handled. The text of the error does not name the account, so a session that the new account stopped can get the message too. It fails at the limit again and waits as before.
- [Many stopped sessions] → One small sleeping process each, only until the switch or the reset.
- [The plugin was updated while a session was open] → The new hooks need `/reload-plugins` in that session.
