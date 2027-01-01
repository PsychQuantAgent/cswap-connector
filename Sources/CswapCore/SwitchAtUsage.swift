extension SwitchAt {
    public static let usage = """
    usage: cswap-connector switch-at --from <account> --to <account> --at <pct>
                                     [--until <time>] [--interval <seconds>]
                                     [--background | --dry-run]
           cswap-connector switch-at --status | --cancel

    Waits until the active account --from has used --at percent of its 5-hour or
    7-day window, whichever is higher, then runs `cswap switch` for --to and ends. A
    5-hour window counts only when its reset is known and more than 1 hour away. If
    the usage of --to is unknown, it waits until it is known. If the switch fails,
    it tries again after 1, 2, 5 and then every 10 minutes, and ends when nobody
    knows the result of 3 attempts within an hour. Because frequent switching can
    get accounts flagged, it also comes at least 3 minutes after the last switch
    that this plugin made, also when it is not known whether that one worked. The
    switch affects every Claude Code session on this machine. Per-model windows
    (such as Fable) are not counted.

    --at 100 means that the limit was reached, not the percentage that is shown: the
    account shows at least 99, and Claude Code's session logs on this Mac hold the error
    of a request that its 5-hour or weekly limit stopped. So at least one request fails
    before the switch. If the logs cannot be read, the account stays.

    <account> is its number in `cswap list`, its alias or its email address. An email
    address that two accounts have is refused; use the number then.

    To use several accounts in order, see `queue --help`.

    Options

      --at          40 to 99.9, or 100 for the limit itself
      --until       stop at this time; ISO 8601 with an offset, such as
                    2026-01-31T14:00:00+08:00 (default: the 7-day reset of --from)
      --interval    seconds between reads, 1 to 3600; with --background at least 10.
                    Without it: 10 minutes, 2 minutes from 15 points before --at, and
                    1 minute from 5 points before it
      --background  keep watching after this terminal or session closes, also after a
                    restart; launchd starts a short look each time, and nothing is left
                    when it ends. Not while there is a queue
      --dry-run     read once, print what it would do now, and exit
      --status      show the one started with --background
      --cancel      stop and remove it

    Exit codes (the last line says the same in words):
      0  switched, and --to is active (with --dry-run: it would switch now;
         with --background: registered; also for --status and --cancel)
      2  wrong arguments
      3  not switched: --to is at or above --at or 99, or no longer in `cswap list`
      4  not switched: --from is no longer the active account; or switched, and
         then someone changed the account by hand
      5  not switched: --until passed
      6  switch failed: every attempt failed until --until passed, or nobody knows
         the result of 3 attempts within an hour
      7  cswap could not be read at the start
      8  with --dry-run: it would keep waiting
      9  with --background or --cancel: it could not be registered, or its
         removal could not be confirmed
    """
}
