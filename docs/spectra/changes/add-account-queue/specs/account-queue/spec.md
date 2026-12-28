## Purpose

A queue of accounts that goes round: which account comes next, when the user is asked, and how a switch is carried out.

## ADDED Requirements

### Requirement: The order follows the resets

The queue SHALL be a list of accounts that the user agreed to. When the 7-day window of an account resets, the account SHALL move to the end. The next account SHALL be the first one in the list that is not in use and can be taken. An account that cannot be taken SHALL keep its place. When a reset time differs by more than 1 hour from the expected one and sorting by reset gives another order, the queue SHALL ask the user and keep the present order until the user agrees.

#### Scenario: A full account

- **WHEN** b@example.com is first in the list and at 99%, and c@example.com is second and at 20%
- **THEN** the next account is c@example.com, and b@example.com stays first

#### Scenario: An extra reset

- **WHEN** all windows reset early and at new times that give another order
- **THEN** the user is told the new order and asked, and the order stays until then

### Requirement: The queue asks for a reason and once

The queue SHALL ask when the account in use reached 80%, or the percentage that the user set, in its 7-day window, and once more at 95%. It SHALL ask once at 95% of the 5-hour window, when that resets in more than 1 hour. The queue SHALL also ask when another account has quota that expires before that of the account in use, once each at 2 days, 1 day and 12 hours before its reset. Each question SHALL be asked once on the whole Mac for each window. When several points have passed, only the latest SHALL be asked. A reset SHALL NOT be a reason. The queue SHALL offer only an account whose usage is known, with at least 10% of its 7-day quota left for at least 1 more hour, and with a 5-hour window that is not full or resets within 1 hour. Without such an account it SHALL NOT ask.

#### Scenario: Two points passed

- **WHEN** an unused account came within 2 days and then within 1 day of its reset without a break
- **THEN** one question is asked, about 1 day

#### Scenario: Little is left

- **WHEN** the only other account has 6% left and resets in 1 day
- **THEN** nothing is asked

#### Scenario: Unknown usage

- **WHEN** cswap cannot say how much the account in use has used
- **THEN** its usage is no reason to ask

### Requirement: The question comes at a break

The `Stop` hook SHALL ask only when its input has both `background_tasks` and `session_crons` and both are empty. It SHALL read cswap only at such a break, and only when 10 minutes have passed since the last look of any session. It SHALL NOT switch and SHALL NOT start anything that switches.

#### Scenario: A task is running

- **WHEN** the account in use is at 85% and a session ends its answer while a background task runs
- **THEN** nothing is asked and cswap is not read

#### Scenario: Two sessions at the same moment

- **WHEN** two sessions reach a break at the same moment and a question is due
- **THEN** one of them shows it

### Requirement: The user sees one line

The question SHALL be one line at the end of the answer that does not make Claude go on. It SHALL name the reason, the next account, what is left there, when that expires, and how many other sessions are working. When that number cannot be found, the line SHALL say so.

#### Scenario: Asked at 80%

- **WHEN** a question is shown
- **THEN** Claude Code sends no further request until the user writes something

### Requirement: Claude learns of the question with the next prompt

The next prompt in the session that showed a question SHALL give Claude the question and the command that carries it out, once, if the question is still open.

#### Scenario: The prompt is about something else

- **WHEN** the next prompt does not answer the question
- **THEN** Claude goes on with the prompt, and the account stays in use

### Requirement: An ordinary end of an answer costs almost nothing

Without a queue, or before the next look is due, the `Stop` hook SHALL start no program.

#### Scenario: No queue

- **WHEN** a session ends its answer on a Mac without a queue
- **THEN** the wrapper ends after one file test

### Requirement: A switch needs an answer or a queue that goes on

An account SHALL be switched only by `queue switch`, which Claude runs after the user agreed, or by the background look of a queue that the user set to go on without an answer. Before a switch, the program SHALL read cswap, and SHALL refuse a target at 99% or more. After it, it SHALL read cswap again, add one line to `history.jsonl`, and tell all sessions.

#### Scenario: No answer

- **WHEN** the user does not answer and the queue does not go on by itself
- **THEN** the account stays in use, also at its limit

### Requirement: Frequent switching is prevented

The program SHALL refuse a switch within 3 minutes of the last one. After the third switch within 1 hour, the queue SHALL pause and ask.

#### Scenario: Two minutes after a switch

- **WHEN** `queue switch` is run 2 minutes after a switch
- **THEN** nothing is switched, and the output says when it is possible

### Requirement: A queue can go on without an answer

When the user set the queue to go on, a LaunchAgent SHALL start one look every 2 minutes, which ends by itself. It SHALL switch only when the account in use reached 99%, or the percentage that the user set, and only to an account that the queue would offer and that is below that percentage. It SHALL exist only while the queue goes on. A failed switch SHALL be tried again after 1, 2, 5 and then every 10 minutes.

#### Scenario: Limit at night

- **WHEN** the account in use reaches 99% and nobody answers
- **THEN** the next account that can be taken is in use within about 2 minutes, and stopped sessions go on

#### Scenario: A queue that waits

- **WHEN** the queue does not go on without an answer
- **THEN** nothing of the plugin is registered with launchd

### Requirement: A switch by hand pauses the queue

When cswap reports another account in use than the queue holds, the queue SHALL pause and ask, and SHALL NOT switch back. When cswap reports none, nothing SHALL change.

#### Scenario: After a restart

- **WHEN** the Mac restarts and cswap names the account that the file holds
- **THEN** the queue goes on with its order, its asked questions and the time of its last switch

### Requirement: The user changes the queue at any time

`queue` SHALL set the order, set the rules, pause, resume and stop, and SHALL print the queue before and after. A queue set with `--once` SHALL drop an account when it is left, SHALL end at its last account, and SHALL end where another queue would pause. There SHALL be one queue at a time.

#### Scenario: Two accounts reset together

- **WHEN** the user sets a queue with two accounts that reset within 1 hour of each other
- **THEN** the output names both, so that the user says which one is first

### Requirement: One file holds the queue

The queue SHALL be stored in `.cswap/queue.json` in the Claude config folder, which `CLAUDE_CONFIG_DIR` moves. The folder SHALL be created with the first queue. Only the user of the Mac SHALL be able to read it. Writing SHALL be atomic and guarded by a lock.

#### Scenario: The plugin is removed

- **WHEN** the plugin is removed and installed again
- **THEN** the queue is still there

### Requirement: A file that cannot be read stops the queue

A `queue.json` that cannot be read, or that a newer version wrote, SHALL NOT be changed and SHALL NOT lead to a switch. The user SHALL be told once.

#### Scenario: A broken file

- **WHEN** the file is cut off and three sessions reach a break
- **THEN** one of them shows the message, and the file stays as it is
