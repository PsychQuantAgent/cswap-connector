## 1. The notice

- [x] 1.1 `SwitchNotice` and `NoticeStore`, following "`current` is a link to the folder of the last notice" and "Five hours"; they cover "Nobody is told late or twice". Verify: `SwitchNoticeTests` has an old notice, a broken one, a directory that cannot be written and many readers at once.
- [x] 1.2 [after: 1.1] `SwitchAt` and `SwitchPlanRun` announce each switch that worked; they cover "Every switch of switch-at gives one notice". Verify: `AnnouncedSwitchTests` has a failed switch, each reason and a restart after a crash.

## 2. Sessions that were not stopped

- [x] 2.1 [after: 1.1] `SwitchNoticeHook` for tool calls, prompts and session starts, following "A session and each of its agents are told", "A session that shows the new account is not told" and "Agents are left to their session"; it covers "Working sessions and agents are told once", "Idle sessions are told with the next prompt" and "A proposal from before the switch is dropped". Verify: `SwitchNoticeHookTests` passes.
- [x] 2.2 [after: 2.1] The first lines of the wrapper and the `PostToolBatch` hook, following "Working sessions are told after a batch of tool calls"; they cover "The hook after tool calls costs almost nothing". Verify: `WrapperInstallTests` passes, and the wrapper is measured with a release build.

- [x] 2.3 [after: 2.2] Hand over the input and the token as input, following "Input and token never go into arguments or an environment"; it covers "Hook input and token stay private". Verify: `WrapperInstallTests` compares the arguments, the environment and every byte of the input, for the installed and the development program, and `HookPrivacyTests` looks at what the program starts.

## 3. Sessions that were stopped

- [x] 3.1 [after: 1.1] `StoppedSession`, `WakeUp` and `SessionInbox`, following "A session was stopped by the account that was left if window and reset are the same", "Two to seven minutes after the switch" and "The waiting process sleeps and looks at files"; they cover "Sessions stopped by the account that was left go on". Verify: `WakeUpTests` passes.
- [x] 3.2 [after: 3.1] `SwitchNoticeHook.secondStart`, following "Claude Code's own start at the reset is blocked once". Verify: `SwitchNoticeHookTests` has a session that got the message, one that got none, one that was stopped again, and another prompt.
- [x] 3.3 [after: 2.2, 3.2] A check with real Claude Code sessions against a fake API server that answers with the limit, a fake login and a fake cswap, following "A stopped session is told through its own inbox". Verify: a working, an idle and a stopped session behave as in the spec, also while Claude Code shows its own wait for the reset, and after the reset.

## 4. Texts

- [x] 4.1 [after: 3.1] The dry run, the skill, README, CHANGELOG and plugin CLAUDE.md; they cover "The status tells a shown 100% from a reached one" and "The skill explains 100% as the limit". Verify: `PlanLimitTests` passes, and content review against the specs.
