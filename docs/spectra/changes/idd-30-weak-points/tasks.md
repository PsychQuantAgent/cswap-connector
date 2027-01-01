Every new Example has a test, with the marker `spectra-scenario: <capability> / <Scenario> / <Example>`.

## 1. Switches with an unknown result

- [x] 1.1 "Frequent switching is prevented", "It keeps a distance to the last switch", "The queue asks for a reason and once". Verify: `SwitchResultTests`, `SwitchAtStartTests`, and `QueueRandomTests` with 4000 sequences.
- [x] 1.2 "A failed switch is tried again" and "The end is reported at the next session start". Verify: `SwitchResultTests`.

## 2. Hooks and wrapper

- [x] 2.1 "Sessions stopped by the account that was left go on" and "Hooks at the same moment do not repeat each other". Verify: `WakeUpTests`, `RateLimitTests`.
- [x] 2.2 "The wrapper reports failures for switch-at". Verify: `SwitchAtCLITests`.
- [x] 2.3 "At 100 the limit itself is the threshold", "Hook input and token stay private", "The hook after tool calls costs almost nothing" and "A limit without an organization counts for each account with its address" say what is accepted. Verify: read them.
