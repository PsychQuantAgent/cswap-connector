## Context

The wrapper runs at every hook and starts the program that belongs to its plugin version. Until 0.6.0 it compared `bin/version` with the version it wanted and replaced `bin/cswap-connector` when they differed. Plugins that are already open cannot be changed.

## Goals / Non-Goals

**Goals:**

- No version replaces or removes the program of another one that is in use.
- An existing registration, also one of 0.6.0 or older, goes on working after the update.
- A run at every prompt does not get slower.

**Non-Goals:**

- Protecting the versions up to 0.6.0 from each other. They still share `bin/`.
- Removing `bin/`.

## Decisions

### One folder per version, and the path says which version it is

`${CLAUDE_PLUGIN_DATA}/versions/<version>/` holds the program and everything the installer needs. The program gets its name only after its checksum was right, so its existence is enough, and no file with the version has to be read. Installs of two versions share nothing, so they can run at once. macOS 13 and 14 use `versions/0.2.0/` in the same way.

### `bin/` belongs to 0.6.0 and older

This version never reads, writes or removes it. An old session that still runs uses it as before, and a registration of an old version still finds its program there. It goes on with the version that was put there last. That can still be changed by a session with 0.6.0 or older, as before. The registration is not rewritten: launchd has read it already, and a watcher must not be stopped for this. `--replace` starts the new plan with the new program.

### A registration names the program of its version

`register` writes the path of the running program into the LaunchAgent file, which now contains the version. Nothing else is needed for restarts and crashes. If `--replace` fails, the old file is put back with its old path.

### Unused for 14 days

A run of the wrapper sets the date of `last-used`, with builtins of the shell only. A version is old when neither that date nor its installation is within 14 days. Only sessions that were open before an update use an old version. Fourteen days are longer than most holidays with a session left open, and at about 11 MB per version they keep little on disk. The time is not what protects a session: its MCP server runs, and a running program is never removed. It matters only for a session without its MCP server. If the program of such a session is gone, the wrapper downloads it again, as after a new installation.

### Registered and running versions stay, whatever their age

A watcher is started by launchd, not by the wrapper, so its use is not noted. The clean-up reads the LaunchAgent files of every label, because a trial has its own, and asks the system for the paths of running programs. It does both only when a version is old. It holds the lock of `switch-at` meanwhile, because `--replace` may put an older registration back, and it does nothing while the lock of another label is held.

### In doubt a version stays

Nothing is removed when the running programs are not known, when a LaunchAgent file of the connector cannot be read, or when the lock is held. Only a folder counts whose name is three numbers with dots, that is not a symbolic link, and that contains nothing but the files the wrapper makes. These files are deleted by name, and then the empty folder.

### The clean-up runs in `usage-update`

Session starts, `cswap_usage` and `--status` start this process in the background for the estimate; no prompt does. Usually the clean-up only lists one folder and reads two dates per version.

## Risks / Trade-offs

- [A session starts the program in the moment between the last check and the deletion] → The date of `last-used` is checked again directly before the program is deleted, so this window is a few milliseconds long, for a version that was unused for 14 days until then. The hook then ends without an error, and the next one that needs the program downloads it again.
- [`bin/` stays, about 11 MB] → It cannot be told from outside whether an old session or registration still needs it.
- [An old session stays on its old version] → This is what the change is for. A new session uses the installed version.
