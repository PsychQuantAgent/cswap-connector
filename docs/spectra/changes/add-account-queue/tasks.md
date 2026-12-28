Every Example of a requirement has a test, in the file named below, with the marker `spectra-scenario: <capability> / <Scenario> / <Example>`.

## 1. The queue

- [x] 1.1 `Queue` and `QueueStore`, following "Files"; they cover "One file holds the queue" and "A file that cannot be read stops the queue". Verify: `QueueStoreTests` has modes, a broken file, a newer format, several writers at once and another config folder.
- [x] 1.2 [after: 1.1] `QueueLook`, following "The order is a list, and a reset moves an account to its end", "One look, used by everything" and "Reasons to ask"; it covers "The order follows the resets", "The queue asks for a reason and once" and "A switch by hand pauses the queue". Verify: `QueueLookTests` passes, with a clock and account lists of its own and no other input.
- [x] 1.3 [after: 1.2] `QueueSwitch`, following "The switch after an answer"; it covers "A switch needs an answer or a queue that goes on" and "Frequent switching is prevented". Verify: `QueueSwitchTests` uses the fake cswap, also with a stop between attempt and result.

## 2. The question

- [x] 2.1 [after: 1.2] The `queue-ask` lines of the wrapper and the `Stop` hook, following "The fast way out needs a clock, and two files give one"; they cover "An ordinary end of an answer costs almost nothing". Verify: `QueueHookTests` runs them with no program on the path, and they are measured with a release build.
- [x] 2.2 [after: 2.1] `QueueAskHook` and `WorkingSessions`, following "At a break, at most every 10 minutes, cswap is read once", "The question is claimed before it is shown" and "Other sessions still working"; they cover "The question comes at a break" and "The user sees one line". Verify: `QueueHookTests` has missing lists, running tasks, hooks at once, a failed read and a failed count, and `HookPrivacyTests` includes the new hook.
- [x] 2.3 [after: 2.2] The next prompt, a new session and the rate limit; they cover "Claude learns of the question with the next prompt", "SessionStart tells the state of the queue" and "Rate-limit failure names the next account of the queue". Verify: `QueueHookTests` passes.

## 3. Going on without an answer

- [x] 3.1 [after: 1.3] `QueueAgent` with `StartInterval`, following "Going on without an answer: a short look by launchd, no resident process"; it covers "A queue can go on without an answer". Verify: `QueueStepTests` passes with a fake launchctl.
- [x] 3.2 [after: 3.1] `switch-at` as a queue that goes round once, following "`switch-at` becomes a queue that goes round once"; it covers "It can outlive the terminal and the session", "Only one can be registered", "A registered switch can be inspected and cancelled", "One switch keeps its options and exit codes" and "Removed options name their replacement". Verify: `SwitchAtQueueTests` passes, and the present `SwitchAtCLITests` and `SwitchAtTests` pass for one switch.
- [x] 3.3 [after: 3.1] What 0.7.0 registered, following "What 0.7.0 registered runs to its end"; it covers "A registration of an older version still ends". Verify: `OldRegistrationTests` has a program that answers, one that is gone and one outside the plugin's data.
- [x] 3.4 [after: 3.2, 3.3] Delete the plan code and its tests; `plan-rules` stays. Verify: the whole suite passes, and `ReaderTests` covers "Only the user's request starts it": only two files may switch.

## 4. Commands and texts

- [x] 4.1 [after: 1.3, 3.1] The `queue` command and the two MCP tools, following "Commands and MCP tools"; they cover "The user changes the queue at any time", "Showing the queue is always possible", "The MCP server exposes four tools", "cswap_queue shows the queue" and "cswap_queue_change does what the command does". Verify: `QueueChangeTests` and `QueueToolsTests` pass.
- [x] 4.2 [after: 4.1] The skill, README, CLAUDE.md and CHANGELOG; they cover "The skill agrees on a queue with the user" and "Only the user's own agreement counts". Verify: content review against the specs, and a search for real accounts, paths and usage figures.
- [x] 4.3 [after: 2.3, 3.2, 4.1] A check with real Claude Code against a fake API server, a fake login and a fake cswap, and one of launchd under a label of its own. Verify: question, answer, switch and notice behave as in the spec in an interactive and a background session, and everything of the trial is removed.

## 5. After the first round

- [x] 5.1 [after: 4.1] The dialog, following "Claude cannot let the queue go on by itself: the user confirms it in a dialog"; it covers "The user confirms going on without an answer in a dialog". Verify: `QueueConsentTests` drives the built server with a client of revision 2026-07-28 and an older one that accept, decline, close, fail and have no dialog, and changes the queue in between.
- [x] 5.2 [after: 4.1] The stored usage with its time; it covers "Showing the queue is always possible". Verify: `QueueChangeTests` and `QueueToolsTests` pass with a cswap that does not answer.
- [x] 5.3 [after: 3.4] Older requirements that spoke of plans, the watcher or one way to switch. Each has an Example with a marked test or the line `No executable check:`. Verify: a search for markers without Example and Examples without marker finds none.
- [x] 5.4 [after: 5.1, 5.2] Skill, README, CLAUDE.md and CHANGELOG. Verify: content review against the specs.
- [ ] 5.5 [after: 5.1] The dialog in real Claude Code against a fake API server. Verify: accept and decline do what the spec says, and everything of the trial is removed.
