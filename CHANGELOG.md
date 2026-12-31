# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- **A queue of accounts that goes round** ([#23](https://github.com/PsychQuantAgent/cswap-connector/issues/23)). The account whose week resets first comes first. At a break, one line asks when it is time to switch. Without an answer the account stays, unless you set the queue to go on. After a switch it does not ask to go back for quota whose point had already passed.
- The queue asks at 80%, 95% and 98% of the week, once each. The first and the last can be changed (`--ask-at`, `--leave-at`). A queue that goes on switches at 98% and does not ask there. An account that has used that much is not offered; `queue switch` still takes it when the queue waits for answers.
- New command `queue`, and two MCP tools: `cswap_queue` shows the queue, `cswap_queue_change` does everything else except the switch. Claude Code asks you in a dialog before the queue may switch without asking, and when such a queue is resumed or gets another account or order.
- **Two accounts with one email address are told apart** by their organization: in the queue, in `switch-at`, in the estimate and in the check after a switch. An account can be named by number, alias or email address; an email address that fits two accounts is refused with the numbers of both. A switch runs `cswap switch <number>`.
- After a rate limit, the next account of the queue is proposed. A proposal now waits for a prompt that you wrote, and not one of an agent or another session.
- **Removed:** plans, that is `switch-at` with `--account`, `--rules`, `--after-reset`, `--replace` or a time as `--at`. `queue set <accounts> --once` takes their place, and the message names the command. A plan that 0.7.0 registered runs to its end. After the update, a question of such a plan is no longer shown.
- `switch-at --background` no longer keeps a program running: macOS starts a short look each time. A 5-hour window that resets within an hour, or whose reset is not known, is no reason to switch any more.
- `switch-at` comes at least 3 minutes after the last switch that the plugin made, and its own switch is in `history.jsonl` from its start, so one with an unknown result counts too. It reads the accounts again right before the switch, and its last line gives the real reason when the end time has passed. If you go back by hand after its switch, it ends with exit code 4 and does not switch again. An option that is given twice is refused, and a dry run reads cswap once.
- New read-only MCP tool **`cswap_settings`** ([#3](https://github.com/PsychQuantAgent/cswap-connector/issues/3)). It shows cswap's own auto-switch settings, each marked as set or default, each account's own threshold, and which accounts are disabled. The `cswap-switch` skill says how to read them, and that Claude changes one only after you agree.
- Line breaks and control characters in what cswap reports, such as an alias or an error message, are replaced by a space. In the text of `cswap_settings`, those in a setting are shown as `\uXXXX`.
- `plan-rules` stays. Claude reads the rules before it proposes a queue; the program itself does not use them, and its text says so now.
