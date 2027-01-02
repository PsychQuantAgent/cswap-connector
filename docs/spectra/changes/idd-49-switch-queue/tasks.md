## 1. Implementation

- [x] 1.1 "An account can have a reminder", "A reminder tells once and changes nothing" and "Without a reminder nothing is said about the use". Verify: `QueueChangeTests`, `QueueLookTests`, `QueueHookTests`, `AccountLimitTests`.
- [x] 1.2 "The queue switches by itself at the limit", "A switch comes from the queue or from the user" and "A switch by hand pauses the queue", also for a queue that an older version set to wait. Verify: `QueueGoingOnTests`, `QueueStepTests`, `QueueStoreTests`, `QueueRandomTests`.
- [x] 1.3 "A line for the user comes at a break", "Claude learns with the next prompt what waits for the user" and "SessionStart tells the state of the queue". Verify: `QueueHookTests`, `QueuePromptTests`.
- [x] 1.4 "An account can have a limit of its own" with the default limit, "More freedom needs the dialog" and "The user hears when no other account is offered". Verify: `AccountLimitTests`, `LimitCorrectionTests`.
- [x] 1.5 "The time to the next look follows the distance". Verify: `LookTimesTests`.
- [x] 1.6 "cswap_queue_change does what the command does" and "The user agrees in a dialog to what the queue does by itself". Verify: `QueueConsentTests`, `QueueToolsTests`.

## 2. Texts

- [x] 2.1 `SKILL.md` with the three words and "The skill keeps quiet within the range of the user", README, the plugin's `CLAUDE.md`, `CHANGELOG.md`. Verify: `SkillTests`.
- [ ] 2.2 After the archive: the purpose and the words of `account-queue`, `account-limits` and `account-reminders`, which a change does not carry.
