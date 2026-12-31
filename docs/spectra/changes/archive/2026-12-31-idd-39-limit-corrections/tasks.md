Every new Example has a test in `LimitCorrectionTests`, with the marker `spectra-scenario: <capability> / <Scenario> / <Example>`.

## 1. Corrections

- [x] 1.1 The background job and `switch-at`: "The limits outlive the queue", "It can outlive the terminal and the session", "Showing the queue is always possible". Verify: the tests count the calls of launchctl.
- [x] 1.2 `undo`: "The last change can be taken back". Verify: tests with a stop between the two files, a reset, and a file that cannot be written.
- [x] 1.3 What is asked, told and agreed to: "An account at its limit is offered again when the limit rises", "More freedom needs the dialog", "The user hears when no other account is offered", "Rate-limit failure records cswap's proposal".
- [x] 1.4 What is shown: "A limit can hold for one week", "What is shown names the limit".

## 2. Text

- [x] 2.1 The skill says which accounts can be named. Verify: read it.
- [x] 2.2 The random sequences pass, but for the one that #30 has. Verify: `CSWAP_RANDOM_SEQUENCES=3000 swift test --filter QueueRandomTests`.
