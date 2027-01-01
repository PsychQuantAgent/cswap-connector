#!/bin/sh
# Resolves the cswap-connector binary and runs one subcommand.
# Fail open: on any problem, `session-context` prints one line, `mcp` prints
# one line to stderr, every other hook prints nothing, and the script exits 0.
# `queue`, `switch-at` and `plan-rules` are not hooks: they print one line to stderr
# and exit 7, so a change that was never stored cannot look like one that was.
#
# Lookup order:
#   1. $CSWAP_CONNECTOR_BIN (development override, e.g. a local `swift build`)
#   2. ${CLAUDE_PLUGIN_DATA}/versions/<version>/cswap-connector, downloaded from
#      the GitHub Release matching this plugin's version and checked against its
#      .sha256. Every version has its own folder, because open sessions keep the
#      plugin they started with. Never use ${CLAUDE_PLUGIN_DATA}/bin: 0.6.0 and
#      older replace the program there, and their registrations start it.
#
# The binary is about 23 MB; with 11 MB, one measured download took 8.7 s, longer
# than the 8 s SessionStart hook budget. So hooks never download in the foreground:
# they start a background install and fail open for that session. The MCP
# server and those three commands, which may wait, join or start the same background
# install and wait for it: the MCP server for at most 25 s, under Claude
# Code's MCP startup timeout, and the commands for at most 150 s.

# switch-notice runs after the tool calls of every session, so it starts no
# program, not even a subshell, unless this session or agent has a notice to get.
# The start of the input says which agent it is; the tool results come after that.
if [ "${1:-}" = "switch-notice" ]; then
  NOTICE="${CLAUDE_PLUGIN_DATA:-$HOME/.claude/plugins/data/cswap-connector}/switch-notice/current"
  [ -e "$NOTICE/notice.json" ] || exit 0
  # Not exported, or every program below would get the input in its environment.
  unset HEAD FIELDS AGENT
  # Up to a NUL, which JSON never has: newlines are part of the input.
  IFS= read -r -d '' -n 4000 HEAD
  FIELDS="${HEAD%%\"tool_calls\"*}"
  if [ "$FIELDS" != "$HEAD" ]; then
    case "$FIELDS" in
      *'"agent_id":"'*) AGENT="${FIELDS#*\"agent_id\":\"}"; AGENT=".${AGENT%%\"*}" ;;
      *) AGENT="" ;;
    esac
    [ -e "$NOTICE/seen-${CLAUDE_CODE_SESSION_ID:-}$AGENT" ] && exit 0
  fi
fi

# queue-ask runs at the end of every answer. Without a queue, or before its next
# look is due, it starts no program: the date of `next-look` is the time of that look.
# `next-look-2` is the same for a queue with limits, which a program before 0.9.0 cannot read.
if [ "${1:-}" = "queue-ask" ]; then
  QUEUE="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/.cswap"
  NEXT="$QUEUE/next-look-2"
  [ -e "$NEXT" ] || NEXT="$QUEUE/next-look"
  [ -e "$NEXT" ] || exit 0
  { : > "$QUEUE/now"; } 2>/dev/null
  [ "$QUEUE/now" -nt "$NEXT" ] || exit 0
fi

# Starts the program with the whole input: the part that was read, then the rest.
# Only through stdin, because every user of this Mac can read arguments.
hand_over() {
  { printf '%s' "$HEAD"; cat; } 2>/dev/null | "$1" switch-notice 2>/dev/null
  exit 0
}

# The token of the session's inbox is for the program only, also when a variable of this name is exported already.
unset INBOX_TOKEN
INBOX_TOKEN="${CLAUDE_CODE_MESSAGING_TOKEN:-}"
unset CLAUDE_CODE_MESSAGING_TOKEN
give_token() { [ -z "$INBOX_TOKEN" ] || export CLAUDE_CODE_MESSAGING_TOKEN="$INBOX_TOKEN"; }

SUB="${1:-}"
REPO="PsychQuantAgent/cswap-connector"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DATA="${CLAUDE_PLUGIN_DATA:-$HOME/.claude/plugins/data/cswap-connector}"

case "$SUB" in queue|switch-at|plan-rules) COMMAND=1 ;; *) COMMAND="" ;; esac

fail() {
  [ "$SUB" = "session-context" ] && echo "cswap-connector: $1"
  [ "$SUB" = "mcp" ] && echo "cswap-connector: $1" >&2
  [ -n "$COMMAND" ] && { echo "cswap-connector: $1" >&2; exit 7; }
  exit 0
}

[ "$(uname -s)" = "Darwin" ] || fail "unsupported platform"

if [ -n "${CSWAP_CONNECTOR_BIN:-}" ]; then
  [ -x "$CSWAP_CONNECTOR_BIN" ] || fail "CSWAP_CONNECTOR_BIN is not executable"
  [ "$SUB" = "switch-notice" ] && hand_over "$CSWAP_CONNECTOR_BIN"
  give_token
  # A file that cannot be started, such as one for another processor, must not end this script without an answer.
  shopt -s execfail 2>/dev/null
  exec "$CSWAP_CONNECTOR_BIN" "$@"
  fail "CSWAP_CONNECTOR_BIN could not be started"
fi

VERSION=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/.claude-plugin/plugin.json" | head -n 1)
[ -n "$VERSION" ] || fail "cannot read plugin version"
# 0.3.0 and later need macOS 15; 0.2.0 is the last version for macOS 13 and 14.
OS=$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)
case "$OS" in ''|*[!0-9]*) ;; *) [ "$OS" -ge 15 ] || VERSION="0.2.0" ;; esac
[ -n "$COMMAND" ] && [ "$VERSION" = "0.2.0" ] && fail "$SUB needs macOS 15"

BIN_DIR="$DATA/versions/$VERSION"
BIN="$BIN_DIR/cswap-connector"
FAILED="$BIN_DIR/last-download-failure"
LOCK="$BIN_DIR/install.lock"

# The program gets this name only after its checksum was right.
installed() {
  [ -x "$BIN" ]
}

# One installer at a time. The lock is a directory holding the installer's
# pid, so a lock left by an installer that was killed is recognised at once.
# A lock without a pid file counts as held for its first minute, because the
# holder writes the pid right after taking the lock. Any lock older than 5
# minutes is dead whatever its pid says (a download is capped at 140 s, and a
# pid can be reused after a crash or reboot).
lock_alive() {
  [ -d "$LOCK" ] || return 1
  [ -z "$(find "$LOCK" -maxdepth 0 -mmin +5 2>/dev/null)" ] || return 1
  holder=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$holder" ]; then
    kill -0 "$holder" 2>/dev/null
    return
  fi
  [ -z "$(find "$LOCK" -maxdepth 0 -mmin +1 2>/dev/null)" ]
}

release_lock() {
  rm -f "$LOCK/pid"
  rmdir "$LOCK" 2>/dev/null
}

# Downloads and verifies the release binary.
# Returns 0 when installed, 1 when the download failed, 2 when another live
# installer holds the lock (the caller may wait for it).
install() {
  mkdir -p "$BIN_DIR" || return 1
  if ! mkdir "$LOCK" 2>/dev/null; then
    lock_alive && return 2
    release_lock
    mkdir "$LOCK" 2>/dev/null || return 2
  fi
  # Another installer may have finished just before.
  installed && { release_lock; return 0; }
  echo $$ > "$LOCK/pid"
  TMP=""
  trap 'rm -f "$TMP"; release_lock; exit 1' INT TERM HUP
  BASE="https://github.com/$REPO/releases/download/v$VERSION"
  rc=1
  if TMP=$(mktemp "$BIN_DIR/download.XXXXXX") \
     && curl -fsL --max-time 120 "$BASE/cswap-connector" -o "$TMP" \
     && EXPECTED=$(curl -fsL --max-time 20 "$BASE/cswap-connector.sha256" | awk '{print $1}') \
     && [ -n "$EXPECTED" ] && [ "$EXPECTED" = "$(shasum -a 256 "$TMP" | awk '{print $1}')" ] \
     && chmod 755 "$TMP" && mv -f "$TMP" "$BIN"; then
    rm -f "$FAILED"
    rc=0
  else
    rm -f "$TMP"
    date +%s > "$FAILED"
  fi
  release_lock
  trap - INT TERM HUP
  return $rc
}

recently_failed() {
  [ -f "$FAILED" ] && [ $(( $(date +%s) - $(cat "$FAILED" 2>/dev/null || echo 0) )) -lt 900 ]
}

# The MCP server gives up after 25 s in total, staying under Claude Code's MCP
# startup timeout (30 s seen in this environment). The commands have no such limit
# and wait longer than a download can take (140 s).
WAIT_SECONDS=25
NEXT="the MCP tools appear in the next session"
[ -n "$COMMAND" ] && { WAIT_SECONDS=150; NEXT="run $SUB again in a minute"; }
DEADLINE=$(( $(date +%s) + WAIT_SECONDS ))

# Waits, until DEADLINE, while a live installer holds the lock.
wait_for_installer() {
  while lock_alive && [ "$(date +%s)" -lt "$DEADLINE" ]; do
    sleep 0.5
  done
}

if [ "$SUB" = "__install" ]; then
  install
  exit 0
fi

# The date of this file tells `ProgramVersions` that the version is in use.
# Only builtins, because this runs at every prompt.
{ true > "$BIN_DIR/last-used"; } 2>/dev/null

if ! installed; then
  case "$SUB" in
    pending-hint|switch-notice|queue-ask)
      # Run before every prompt and after tool calls and answers; nothing to deliver until
      # stop-failure, queue or switch-at (which need the binary) has run.
      exit 0 ;;
    mcp|queue|switch-at|plan-rules)
      # These never download in the foreground either: they start the same
      # background install as the hooks (or join the one already running,
      # usually the SessionStart hook's) and wait until DEADLINE. If Claude
      # Code stops the server, the download still finishes.
      mkdir -p "$BIN_DIR" 2>/dev/null || fail "cannot create the folder for the binary"
      while ! installed; do
        recently_failed && fail "binary download failed recently; retry in under 15 min"
        lock_alive || { nohup "$0" __install </dev/null >/dev/null 2>&1 & }
        sleep 0.5   # lets a just-started installer take the lock
        wait_for_installer
        installed && break
        [ "$(date +%s)" -lt "$DEADLINE" ] \
          || fail "the v$VERSION binary is still downloading; $NEXT"
      done ;;
    *)
      recently_failed && fail "binary download failed recently; retry in under 15 min"
      # The whole list is redirected, not only nohup: a background subshell
      # would otherwise keep the hook's stdout open until the download ends.
      { lock_alive || nohup "$0" __install; } </dev/null >/dev/null 2>&1 &
      fail "installing the v$VERSION binary in the background; account usage appears from the next session" ;;
  esac
fi

[ "$SUB" = "switch-notice" ] && hand_over "$BIN"
give_token
# The clean-up of another session can remove an old version at this moment. A
# failed exec would end the script with an error; with execfail it goes on.
shopt -s execfail 2>/dev/null
exec "$BIN" "$@"
fail "the v$VERSION binary could not be started"
