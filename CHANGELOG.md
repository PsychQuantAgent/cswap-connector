# Changelog

Notes for released versions are on the [releases page](https://github.com/PsychQuantAgent/cswap-connector/releases).

## Unreleased

- **A queue of accounts that goes round** ([#23](https://github.com/PsychQuantAgent/cswap-connector/issues/23)). The account whose week resets first comes first. At a break, one line asks when it is time to switch. Without an answer the account stays, unless you set the queue to go on.
- New command `queue`, and two MCP tools: `cswap_queue` shows the queue, `cswap_queue_change` does everything else except the switch. Claude Code asks you in a dialog before the queue may switch without asking.
- After a rate limit, the next account of the queue is proposed.
- **Removed:** plans, that is `switch-at` with `--account`, `--rules`, `--after-reset`, `--replace` or a time as `--at`. `queue set <accounts> --once` takes their place, and the message names the command. A plan that 0.7.0 registered runs to its end.
- `switch-at --background` no longer keeps a program running: macOS starts a short look each time. A 5-hour window that resets within an hour is no reason to switch any more.
- `plan-rules` stays. Claude reads the rules before it proposes a queue.
