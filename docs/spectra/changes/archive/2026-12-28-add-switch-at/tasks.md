## 1. Core

- [x] 1.1 `SwitchAtOptions` parses and checks the command line, so that "Arguments are checked before watching starts" holds, following "The first read validates the arguments". Verify: `SwitchAtOptionsTests` passes.
- [x] 1.2 `SwitchDecision` returns wait, switch or stop, following "Decision logic is a pure function" and "A stale reading keeps the loop waiting"; it covers "It stops without switching when the agreement no longer fits", "An unknown target is waited for" and "Failed and stale readings never cause a switch". Verify: `SwitchDecisionTests` passes.
- [x] 1.3 `AccountSwitcher` runs the switch, following "Only AccountSwitcher runs cswap switch" and "The switch gets 120 seconds", and "Reader invokes only read-only cswap commands" keeps its guard. Verify: `ReaderTests` passes, including the test that plants a switch call in another file.
- [x] 1.4 [after: 1.1, 1.2, 1.3] `SwitchAt` runs the loop, so that "It switches once when the account reaches the threshold", "A failed switch is tried again", "Progress and outcome are printed as they happen" and "Dry run reports one decision" hold, following "Dry run makes one decision and exits" and "A failed switch is tried again at the next read". Verify: `SwitchAtTests` passes without real sleeping.
- [x] 1.5 [after: 1.1] `SwitchAgent` registers, shows and removes the LaunchAgent, following "A LaunchAgent keeps it running"; it covers "It can outlive the terminal and the session", "Only one can be registered" and "A registered switch can be inspected and cancelled". Verify: `SwitchAgentTests` passes with a fake `launchctl`; one real registration under a test label with a fake cswap survives a killed process and removes itself.

## 2. Command line and wrapper

- [x] 2.1 [after: 1.4] The binary accepts `switch-at` and documents its exit codes, following "Exit codes are separate from the hooks". Verify: `SwitchAtCLITests` runs the built binary with a fake cswap; hooks still exit 0.
- [x] 2.2 "The wrapper reports failures for switch-at". Verify: `WrapperTests` passes.

## 3. Texts

- [x] 3.1 [after: 2.1] README, plugin CLAUDE.md, plugin descriptions, MCP instructions and the `cswap-switch` skill describe the new behaviour, so that "Only the user's request starts it" and "Claude proposes switches and never runs them unasked" hold. Verify: content review against both specs, and `claude plugin validate`.
