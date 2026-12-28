# cswap-connector

A Claude Code plugin that connects to [claude-swap](https://github.com/realiti4/claude-swap) (`cswap`), a multi-account switcher for Claude Code subscriptions.

- **At session start**, Claude sees which account is active and how much 5-hour, weekly and per-model quota each account has left, with reset times.
- **Mid-session**, Claude can re-check through two read-only MCP tools: `cswap_usage` and `cswap_switch_preview`.
- **After a rate-limit failure**, if cswap's own auto-switch strategy would move to another account, you get one desktop notification per session, and Claude proposes that account on your next message.

- **When you ask for it**, Claude can set up one switch in advance: "when this account reaches 99%, switch to b@example.com".

The plugin never switches accounts unasked. Claude shows `cswap switch <email>` (all sessions) or `cswap run <email>` (this terminal only) and runs it only after you agree. Spending another account's quota is your decision.

### Switch at a given usage

`switch-at` waits until the active account reaches the usage you name, switches to the account you name, and ends:

```
cswap-connector switch-at --from <email> --to <email> --at <pct> [--until <time>] [--interval <seconds>] [--background | --dry-run]
cswap-connector switch-at --status | --cancel
```

- It compares `--at` with the higher of the 5-hour and 7-day windows. Per-model windows are not counted.
- It never moves on to a third account and never switches back. If `cswap switch` fails, or the target's usage cannot be read, it tries again at the next read. It ends without switching if you switch by hand, if the target is full or no longer in `cswap list`, or at `--until` (by default, the 7-day reset of `--from`).
- The switch affects all Claude Code sessions on the machine.
- Claude sets it up only when you name the target account and the threshold, and uses `--background`: a LaunchAgent keeps it running after the session closes and after a restart, and it removes itself when it ends. Only one can run at a time.
- Ask Claude for its status, or to cancel it. The log is `switch-at.log` in the plugin's data directory. Cancel it before you uninstall the plugin, because uninstalling deletes the binary it runs.
- The exit code and the last line say what happened; `cswap-connector switch-at --help` lists the codes.

This repo is both the plugin and a single-plugin marketplace. Design: [PsychQuantAgent/claude-hot-limit#42](https://github.com/PsychQuantAgent/claude-hot-limit/issues/42).

## Requirements

- macOS 15. On macOS 13 and 14 the plugin installs 0.2.0, the last version for them.
- [claude-swap](https://github.com/realiti4/claude-swap) 1.x (`uv tool install claude-swap`) with at least one account added. Its JSON contract `schemaVersion: 1` is the only one supported.

## Install

```bash
claude plugin marketplace add PsychQuantAgent/cswap-connector
claude plugin install cswap-connector@cswap-connector
```

On first use the plugin downloads its signed, notarized binary from this repo's GitHub Release for the installed version and checks it against the published SHA-256.

## What it does and does not touch

- The hooks and the MCP server run only `cswap list --json` and `cswap auto --once --dry-run --json`. Neither changes cswap's state.
- `switch-at` also runs `cswap switch <email> --json`, and ends once that has succeeded. No hook and no MCP tool starts it.
- Every failure (cswap missing, an error, a 5-second timeout, an unsupported version) produces at most one line and never blocks a session. `switch-at` is not a hook: it retries failed reads and reports its outcome in its exit code.
- Writes only under the plugin data directory: the downloaded binary, and a short-lived proposal file per session that is deleted when delivered or after 30 minutes. The one exception is `switch-at --background`: besides its log and lock file there, it writes one LaunchAgent, `~/Library/LaunchAgents/com.psychquantagent.cswap-connector.switch-at.plist`, and removes it when it ends.
- Sends nothing over the network itself, apart from downloading its own binary; cswap does its usual usage queries.

## Development

```bash
swift test                                  # unit + stdio MCP tests
CSWAP_CONNECTOR_BIN=$PWD/.build/debug/cswap-connector \
  claude --plugin-dir ./plugins/cswap-connector
make release-signed DEVELOPER_ID=<sha1>     # universal build, sign, notarize, checksum
```

## License

To be decided.
