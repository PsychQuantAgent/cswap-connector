Every Example has a test in `AccountLimitTests`, `QueueUndoTests` or `QueueToolsTests`, with the marker `spectra-scenario: <capability> / <Scenario> / <Example>`.

## 1. The limits

- [x] 1.1 `AccountLimits` and `limits.json`, following "A file of its own, written first" and "Older versions"; they cover "The limits outlive the queue". Verify: tests for the file, its mode, a broken one and the format of the queue.
- [x] 1.2 [after: 1.1] `Queue.leave(entry, now)` and its four uses, following "One function gives the rule for an account" and "The limit is for the week"; they cover "An account can have a limit of its own" and "An account at its limit is offered again when the limit rises". Verify: tests at each step before the reset.
- [x] 1.3 [after: 1.2] `limit` and `skip`, following "For one week" and "Skip is not a limit of 0"; they cover "A limit can hold for one week" and "An account can be skipped for one round".

## 2. Taking back and agreeing

- [x] 2.1 [after: 1.3] `undo`, following "Undo restores what the user set"; it covers "The last change can be taken back".
- [x] 2.2 [after: 2.1] The dialog; it covers "More freedom needs the dialog".

## 3. Text and tools

- [x] 3.1 [after: 1.3] The view, the questions and the JSON; they cover "What is shown names the limit".
- [x] 3.2 [after: 2.1] The command and the tool; they cover "cswap_queue_change does what the command does".
- [x] 3.3 [after: 3.2] The skill, README and CHANGELOG; they cover "The skill agrees on the limits with the user". Verify: content review, and a search for real accounts, paths and usage figures.
- [x] 3.4 [after: 3.2] Random sequences of changes and looks: the limits are never passed without the user, and `undo` twice changes nothing.
