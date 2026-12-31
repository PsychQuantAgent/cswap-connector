Every new Example has a test in `AccountLimitTests` or `QueueUndoTests`, with its marker.

- [x] 1 The line without another account, and the note after a rate limit; they cover "The user hears when no other account is offered".
- [x] 2 `undo` and the background job; they cover "The last change can be taken back" and "The limits outlive the queue".
- [x] 3 What is shown; it covers "What is shown names the limit".
- [x] 4 The low findings of the second check, each with a test where it changes behaviour, and the texts.
