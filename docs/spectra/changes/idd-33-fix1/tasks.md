Every new Example has a test in `AccountLimitTests` or `QueueUndoTests`, with its marker.

- [x] 1 `undo`: only for a queue, bound to the edition that it left, with the checks of `resume`; it covers "The last change can be taken back".
- [x] 2 Files and older versions; they cover "The limits outlive the queue".
- [x] 3 Limits after the end of a queue and without a reported reset; they cover "A limit can hold for one week" and "An account can be skipped for one round".
- [x] 4 The dialog and the yes; they cover "More freedom needs the dialog".
- [x] 5 Open questions and the texts for both windows; they cover "An account at its limit is offered again when the limit rises" and "An account can have a limit of its own".
- [x] 6 The skill, README, the help and the schema. Verify: content review.
