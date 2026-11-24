#!/bin/sh
# Resolves the cswap-connector binary and runs one subcommand.
# Fail open: on any problem, `session-context` prints one line, `mcp` prints
# one line to stderr, every other hook prints nothing, and the script exits 0.
# `switch-at` is not a hook: it prints one line to stderr and exits 7, so a
# switch that was never set up cannot look like one that was.
#
# Lookup order:
#   1. $CSWAP_CONNECTOR_BIN (development override, e.g. a local `swift build`)
#   2. ${CLAUDE_PLUGIN_DATA}/bin/cswap-connector, downloaded from the GitHub
#      Release matching this plugin's version and checked against its .sha256
#
# The binary is about 11 MB; one measured download took 8.7 s, longer than the
# 8 s SessionStart hook budget. So hooks never download in the foreground:
# they start a background install and fail open for that session. The MCP
# server and switch-at, which may wait, first wait for an install already
# running, then install in the foreground if the binary is still missing.

SUB="${1:-}"
REPO="PsychQuantAgent/cswap-connector"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DATA="${CLAUDE_PLUGIN_DATA:-$HOME/.claude/plugins/data/cswap-connector}"

fail() {
  [ "$SUB" = "session-context" ] && echo "cswap-connector: $1"
  [ "$SUB" = "mcp" ] && echo "cswap-connector: $1" >&2
  [ "$SUB" = "switch-at" ] && { echo "cswap-connector: $1" >&2; exit 7; }
  exit 0
}

[ "$(uname -s)" = "Darwin" ] || fail "unsupported platform"

if [ -n "${CSWAP_CONNECTOR_BIN:-}" ]; then
  [ -x "$CSWAP_CONNECTOR_BIN" ] || fail "CSWAP_CONNECTOR_BIN is not executable"
  exec "$CSWAP_CONNECTOR_BIN" "$@"
fi

VERSION=$(sed -n 's/.*"version"[[:space:]]*:[[:space:]]*"\([^"]*\)".*/\1/p' "$ROOT/.claude-plugin/plugin.json" | head -n 1)
[ -n "$VERSION" ] || fail "cannot read plugin version"
# 0.3.0 and later need macOS 15; 0.2.0 is the last version for macOS 13 and 14.
OS=$(sw_vers -productVersion 2>/dev/null | cut -d. -f1)
case "$OS" in ''|*[!0-9]*) ;; *) [ "$OS" -ge 15 ] || VERSION="0.2.0" ;; esac
[ "$SUB" = "switch-at" ] && [ "$VERSION" = "0.2.0" ] && fail "switch-at needs macOS 15"

BIN_DIR="$DATA/bin"
BIN="$BIN_DIR/cswap-connector"
STAMP="$BIN_DIR/version"
FAILED="$BIN_DIR/last-download-failure"
LOCK="$BIN_DIR/install.lock"

installed() {
  [ -x "$BIN" ] && [ "$(cat "$STAMP" 2>/dev/null)" = "$VERSION" ]
}

# Downloads and verifies the release binary. Returns non-zero on failure.
install() {
  mkdir -p "$BIN_DIR" || return 1
  # One installer at a time; a lock older than 10 minutes is considered stale.
  if ! mkdir "$LOCK" 2>/dev/null; then
    find "$LOCK" -maxdepth 0 -mmin +10 -exec rmdir {} \; 2>/dev/null
    mkdir "$LOCK" 2>/dev/null || return 1
  fi
  BASE="https://github.com/$REPO/releases/download/v$VERSION"
  TMP=$(mktemp "$BIN_DIR/download.XXXXXX") || { rmdir "$LOCK"; return 1; }
  if curl -fsL --max-time 120 "$BASE/cswap-connector" -o "$TMP" \
     && EXPECTED=$(curl -fsL --max-time 20 "$BASE/cswap-connector.sha256" | awk '{print $1}') \
     && [ -n "$EXPECTED" ] && [ "$EXPECTED" = "$(shasum -a 256 "$TMP" | awk '{print $1}')" ] \
     && chmod 755 "$TMP" && mv -f "$TMP" "$BIN" && printf '%s\n' "$VERSION" > "$STAMP"; then
    rm -f "$FAILED"; rmdir "$LOCK"; return 0
  fi
  rm -f "$TMP"; date +%s > "$FAILED"; rmdir "$LOCK"; return 1
}

recently_failed() {
  [ -f "$FAILED" ] && [ $(( $(date +%s) - $(cat "$FAILED" 2>/dev/null || echo 0) )) -lt 900 ]
}

# Waits up to 60 s for another installer (usually a hook's background install,
# which starts at the same moment as the MCP server) to release the lock.
wait_for_installer() {
  i=0
  while [ -d "$LOCK" ] && [ "$i" -lt 120 ]; do
    sleep 0.5
    i=$((i + 1))
  done
}

if [ "$SUB" = "__install" ]; then
  install
  exit 0
fi

if ! installed; then
  case "$SUB" in
    pending-hint)
      # Runs before every prompt; nothing to deliver until stop-failure (which
      # needs the binary) has run.
      exit 0 ;;
    mcp|switch-at)
      wait_for_installer
      if ! installed; then
        recently_failed && fail "binary download failed recently; retry in under 15 min"
        install || fail "could not install the v$VERSION binary"
      fi ;;
    *)
      recently_failed && fail "binary download failed recently; retry in under 15 min"
      # The whole list is redirected, not only nohup: a background subshell
      # would otherwise keep the hook's stdout open until the download ends.
      { [ -d "$LOCK" ] || nohup "$0" __install; } </dev/null >/dev/null 2>&1 &
      fail "installing the v$VERSION binary in the background; account usage appears from the next session" ;;
  esac
fi

exec "$BIN" "$@"
