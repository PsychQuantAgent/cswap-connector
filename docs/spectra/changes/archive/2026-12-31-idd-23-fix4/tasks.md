Every Example of a requirement has a test with the marker `spectra-scenario: <capability> / <Scenario> / <Example>`.

- [x] 1.1 The result of a switch in the queue; it covers "A switch needs an answer or a queue that goes on", "Frequent switching is prevented" and "A switch by hand pauses the queue". Verify: `SwitchResultTests`, `QueueGoingOnTests` and `QueueSwitchTests` pass.
- [x] 1.2 [after: 1.1] The same for `switch-at`; it covers "A failed switch is tried again", "It keeps a distance to the last switch", "It can outlive the terminal and the session" and "The end is reported at the next session start". Verify: `SwitchResultTests` and `SwitchAtStartTests` pass.
- [x] 1.3 [after: 1.2] Random sequences with long gaps, sleeps during and after a switch, and slow reads. Verify: `QueueRandomTests` passes with 3000 sequences, and fails when the old time limit is put back.
- [x] 1.4 [after: 1.3] Prompts and texts; it covers "Claude learns of the question with the next prompt", "SessionStart tells the state of the queue" and "The next prompt delivers the proposal once". Verify: `QueuePromptTests`, `QueueHookTests` and `RateLimitTests` pass.
- [x] 1.5 [after: 1.4] The late yes; it covers "The user confirms going on without an answer in a dialog". Verify: `QueueDialogTests` passes.
- [x] 1.6 [after: 1.5] README, CHANGELOG, CLAUDE.md and the skill. Verify: content review against the specs.
