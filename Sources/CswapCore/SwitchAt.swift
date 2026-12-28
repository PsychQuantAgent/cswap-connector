import Foundation

public enum SwitchAtExit: Int32, CaseIterable, Sendable {
    case switched = 0
    case badArguments = 2
    case targetUnavailable = 3
    case activeChanged = 4
    case untilPassed = 5
    case switchFailed = 6
    case cannotRead = 7
    case wouldWait = 8
    case agentFailed = 9

    /// Nothing was watched, so the line is an error message rather than an outcome.
    public var isError: Bool { [.badArguments, .cannotRead, .agentFailed].contains(self) }
}

public struct SwitchAtOutcome: Error, Equatable, Sendable {
    public let exit: SwitchAtExit
    public let line: String

    public init(exit: SwitchAtExit, line: String) {
        self.exit = exit
        self.line = line
    }
}

/// Waits until one account reaches a given usage, switches to another named account, and ends once that succeeded.
public struct SwitchAt {
    public static let usage = """
    usage: cswap-connector switch-at --from <email> --to <email> --at <pct>
                                     [--until <time>] [--interval <seconds>]
                                     [--background | --dry-run]
           cswap-connector switch-at --account <email> [--at <pct> | --at <time>] [--after-reset keep|end]
                                     --account <email> [...] ...
                                     [--rules use-what-expires-first | use-everything-up]
                                     [--until <time>] [--interval <seconds>]
                                     [--replace] --background | --dry-run
           cswap-connector switch-at --status | --cancel

    One switch (--from, --to)

    Waits until the active account --from has used --at percent of its 5-hour or
    7-day window, whichever is higher, then runs `cswap switch <to>` and ends. If
    the usage of --to is unknown, it waits until it is known. If the switch fails,
    it tries again after 1, 2, 5 and then every 10 minutes, because frequent
    switching can get accounts flagged. The switch affects every Claude Code session
    on this machine. Per-model windows (such as Fable) are not counted. --at 100 means
    that the limit was really reached, as below.

    A plan (two or more --account, in order)

    Starts on the first account, which must be the active one, and keeps the order
    given. --rules says when an account without --at is left:

      use-what-expires-first   (default) at 99, or at 100 in the last hour before its
                               7-day reset, and at the latest at that reset
      use-everything-up        at 100, and at the latest at its 7-day reset

    100 means that the limit was reached, not the percentage that is shown: the account
    shows at least 99, and Claude Code's session logs on this Mac hold the error of a
    request that its 5-hour or weekly limit stopped. So at least one request fails before
    the switch. If the logs cannot be read, the account stays.

    Each --at belongs to the --account before it and replaces these rules for that
    account: a usage, which holds exactly, or a time, or earlier at 99 (100 in the last
    hour before the reset). Then the plan switches to the first account in the list that
    it has not used yet and that is below its own limit, at most 99. A
    full account is passed over and can be taken at a later switch, once its window has
    reset. An account whose usage cannot be read is not taken. While no account can be
    taken, the plan stays on the one in use, also at its reset. A failed switch is tried
    again after 1, 2, 5 and then every 10 minutes. The plan ends when it has switched to
    its last unused account, when --until passes, when someone switches by hand, or with
    --cancel.

    --after-reset says what happens to an account that resets before its turn: keep
    its place (also without this option), or move to the end. Without it, such a reset
    can raise a question for the user, which waits for the next session start or
    prompt; the plan goes on unchanged.

    --replace puts the new plan in the place of the running one. It starts from the
    account in use and cannot contain others that the running plan has used. If the new
    plan cannot be registered, the running one goes on.

    Options

      --at          40 to 99.9, or 100 for the limit itself; in a plan also a time,
                    ISO 8601 with an offset
      --until       stop at this time; ISO 8601 with an offset, such as
                    2026-01-31T14:00:00+08:00 (default: the 7-day reset of --from;
                    for a plan, the latest 7-day reset of its accounts, which
                    --dry-run shows and --background needs spelled out)
      --interval    seconds between reads, 1 to 3600 (default: 60)
      --background  keep watching after this terminal or session closes, also
                    after a restart; launchd runs it, one switch or plan at a
                    time, and it removes itself when it ends
      --dry-run     read once, print what it would do now, and exit; for a plan, also
                    what the user has to choose and what happens in each case
      --status      show the one started with --background, and how far a plan is
      --cancel      stop and remove it; a switch already running still finishes

    Exit codes (the last line says the same in words):
      0  switched, and --to is active (with --dry-run: it would switch now;
         with --background: registered; also for --status and --cancel)
      2  wrong arguments
      3  not switched: --to is at or above --at or 99, or no longer in `cswap list`
      4  not switched: --from is no longer the active account; for a plan, not
         started: its first account is not the active one
      5  not switched: --until passed
      6  switch failed: every attempt failed until --until passed
      7  cswap could not be read at the start
      8  with --dry-run: it would keep waiting
      9  with --background or --cancel: it could not be registered, or its
         removal could not be confirmed
    """

    static let retryDelay: TimeInterval = 5
    static let attempts = 3
    /// How long one `cswap switch` can run.
    static let switchTimeout = AccountSwitcher.timeout

    let reader: Reader
    let switcher: AccountSwitcher
    let now: () -> Date
    let sleep: (TimeInterval) -> Void
    let log: (String) -> Void
    /// Gets the notice of each switch that worked.
    let announce: (SwitchNotice) -> Void

    public init(
        reader: Reader = Reader(),
        switcher: AccountSwitcher = AccountSwitcher(),
        now: @escaping () -> Date = { Date() },
        sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        log: @escaping (String) -> Void,
        announce: @escaping (SwitchNotice) -> Void = { _ in }
    ) {
        self.reader = reader
        self.switcher = switcher
        self.now = now
        self.sleep = sleep
        self.log = log
        self.announce = announce
    }

    public func run(_ options: SwitchAtOptions, limits: LimitErrorSearch) -> SwitchAtOutcome {
        switch prepare(options) {
        case .failure(let outcome):
            return outcome
        case .success(let (options, until, accounts)):
            if options.dryRun { return dryRun(options, until, accounts) }
            log(Self.announcement(options, until))
            return watch(options, until, firstReading: .success(accounts), since: now(), limits)
        }
    }

    /// Checks the arguments against the account list and fixes `until`, without watching.
    public func check(_ options: SwitchAtOptions) -> Result<SwitchAtOptions, SwitchAtOutcome> {
        prepare(options).flatMap { options, until, accounts in
            if case .stop(let reason) = decide(accounts, options, until) {
                return .failure(stopped(reason, accounts, options, until))
            }
            return .success(options.with(until: until))
        }
    }

    /// Continues a registered run. Limit errors count from `since` on, when it was registered. At login cswap may not be readable yet, so the first read is retried like any other.
    public func resume(_ options: SwitchAtOptions, until: Date, since: Date, limits: LimitErrorSearch) -> SwitchAtOutcome {
        log(Self.announcement(options, until))
        return watch(options, until, firstReading: nil, since: since, limits)
    }

    // MARK: - Steps

    private typealias Prepared = (options: SwitchAtOptions, until: Date, accounts: [Account])

    private func prepare(_ options: SwitchAtOptions) -> Result<Prepared, SwitchAtOutcome> {
        switch firstRead() {
        case .failure(let failure):
            return .failure(SwitchAtOutcome(exit: .cannotRead, line: failure.message))
        case .success(let accounts):
            if let error = options.check(against: accounts) {
                return .failure(SwitchAtOutcome(exit: .badArguments, line: error.message))
            }
            guard let until = options.until ?? weeklyReset(of: options.from, in: accounts) else {
                return .failure(SwitchAtOutcome(
                    exit: .badArguments, line: "cswap reports no 7-day reset time for \(options.from); pass --until"))
            }
            return .success((options, until, accounts))
        }
    }

    private func dryRun(_ options: SwitchAtOptions, _ until: Date, _ accounts: [Account]) -> SwitchAtOutcome {
        let status = statusLine(.success(accounts), options)
        switch decide(accounts, options, until) {
        case .stop(let reason):
            return stopped(reason, accounts, options, until)
        case .switchNow:
            return SwitchAtOutcome(exit: .switched, line: "would switch: to \(options.to) now (\(status))")
        case .waitForTarget:
            return SwitchAtOutcome(
                exit: .wouldWait,
                line: "would keep waiting: \(status); it switches when the usage of \(options.to) is known and below \(AccountsBlock.formatPercent(options.leave.fullFrom))")
        case .wait, .waitForLimit:
            return SwitchAtOutcome(
                exit: .wouldWait, line: "would keep waiting: \(status); it switches at \(options.leave.text)"
                    + (options.at < LeaveCondition.lastHourLimit ? "" : ", so after at least one request has failed"))
        }
    }

    /// The attempts that did not lead to `to` being active.
    private struct FailedAttempts {
        var count = 0
        var last = ""
        /// The usage of `from` at the last attempt.
        var reached = ""
        /// For running sessions, if the last attempt turns out to have worked.
        var notice: SwitchNotice?
        var retry = RetryWait()
    }

    private func watch(
        _ options: SwitchAtOptions, _ until: Date, firstReading: Result<[Account], ReaderFailure>?, since: Date, _ limits: LimitErrorSearch
    ) -> SwitchAtOutcome {
        var failed = FailedAttempts()
        var waitingForTarget = false
        var errors = LimitErrors()
        func deadline() -> SwitchAtOutcome {
            if failed.count > 0 {
                let times = failed.count == 1 ? "once" : "\(failed.count) times"
                return SwitchAtOutcome(
                    exit: .switchFailed, line: "switch failed: tried \(times) before \(Self.timestamp(until)); \(failed.last)")
            }
            if waitingForTarget {
                return SwitchAtOutcome(
                    exit: .untilPassed,
                    line: "not switched: \(Self.timestamp(until)) passed while the usage of \(options.to) was unknown")
            }
            return stopped(.untilPassed, [], options, until)
        }
        var lastStatus = ""
        var pending = firstReading
        while true {
            let ended = now() >= until
            if ended, failed.count == 0 { return deadline() }

            // Each read creates Foundation process and pipe objects; free them now, since this can run for days.
            let reading = pending ?? autoreleasepool { reader.accounts() }
            pending = nil
            if case .success(let accounts) = reading, failed.count > 0, active(accounts) == options.to {
                return switched(options, failed.reached, failed.notice)
            }
            if ended { return deadline() }

            let decision = (try? reading.get()).map { decide($0, options, until, errors) }
            var status = statusLine(reading, options)
            // The logs can be large, so they are read only when a limit error would decide.
            if decision == .waitForLimit, let accounts = try? reading.get() {
                let found = limits.look(since: since, now: now())
                errors = errors.merging(found ?? LimitErrors(), now: now())
                // The look can take seconds, in which someone can switch by hand. So the accounts are read again before a switch.
                if decide(accounts, options, until, errors) != decision { continue }
                status += "; " + limitNotReached(options.from, accounts, canReadLogs: found != nil)
            }
            if status != lastStatus { log(status) }
            lastStatus = status

            if case .success(let accounts) = reading, let decision {
                if decision == .waitForTarget, !waitingForTarget {
                    log("\(options.from) reached \(reached(options, accounts)); waiting until the usage of \(options.to) is known")
                }
                // The read itself can outlast `until`.
                if decision == .stop(.untilPassed) { return deadline() }
                waitingForTarget = decision == .waitForTarget
                switch decision {
                case .stop(let reason):
                    return stopped(reason, accounts, options, until)
                case .switchNow where failed.retry.blocks(now()):
                    break
                case .switchNow:
                    if failed.count == 0 { log("running `cswap switch \(options.to)`") }
                    failed.reached = reached(options, accounts)
                    failed.notice = SwitchNotice(
                        from: options.from, to: options.to, why: why(options.leave, options.from, accounts, reset: nil, errors: errors),
                        toUsed: used(options.to, accounts), at: now(), limits: LimitErrors.resets(of: accounts.first { $0.email == options.from }, now: now()))
                    guard let error = attempt(options.to)?.error else { return switched(options, failed.reached, failed.notice) }
                    if error != failed.last { log("switch attempt failed: \(error); trying again") }
                    failed.last = error
                    failed.count += 1
                    failed.retry = failed.retry.failing(at: now())
                case .wait, .waitForLimit, .waitForTarget:
                    break
                }
            }
            sleep(min(options.interval, max(0, until.timeIntervalSince(now()))))
        }
    }

    struct FailedAttempt {
        let error: String
        /// Whether `cswap switch` ended by itself.
        let exited: Bool
        /// The active account in the read after it, if there was one.
        let active: String?
    }

    /// Switches and reads the list again. Returns nil when `to` is active, whatever cswap reported.
    func attempt(_ to: String) -> FailedAttempt? {
        let reply = switcher.switchTo(to)
        let detail = reply.error.map { " (cswap: \($0))" } ?? ""
        switch reader.accounts() {
        case .failure(let failure):
            return FailedAttempt(error: "no reading, \(failure.message)\(detail)", exited: reply.exited, active: nil)
        case .success(let accounts):
            let active = active(accounts)
            return active == to ? nil : FailedAttempt(
                error: "\(active ?? "no account") is still active\(detail)", exited: reply.exited, active: active)
        }
    }

    private func decide(_ accounts: [Account], _ options: SwitchAtOptions, _ until: Date, _ errors: LimitErrors? = nil) -> SwitchDecision {
        SwitchDecision.decide(accounts: accounts, from: options.from, to: options.to, at: options.leave, errors: errors, until: until, now: now())
    }

    func active(_ accounts: [Account]) -> String? {
        accounts.first { $0.active == true }?.email
    }

    /// Why this account is left now, for running sessions.
    func why(_ leave: LeaveCondition, _ email: String, _ accounts: [Account], reset: Date?, errors: LimitErrors?) -> String? {
        let state = PlanDecision.state(leave, accounts.first { $0.email == email }, reset: reset, errors: errors, now())
        guard case .met(let reason) = state else { return nil }
        return reason.text(email, used: used(email, accounts))
    }

    private func switched(_ options: SwitchAtOptions, _ reached: String, _ notice: SwitchNotice?) -> SwitchAtOutcome {
        notice.map(announce)
        return SwitchAtOutcome(exit: .switched, line: "switched: \(options.to) is now active (\(options.from) reached \(reached))")
    }

    private func stopped(_ reason: SwitchDecision.Stop, _ accounts: [Account], _ options: SwitchAtOptions, _ until: Date) -> SwitchAtOutcome {
        switch reason {
        case .untilPassed:
            return SwitchAtOutcome(
                exit: .untilPassed,
                line: "not switched: \(Self.timestamp(until)) passed before \(options.from) reached \(options.leave.text)")
        case .activeChanged(let active):
            return SwitchAtOutcome(
                exit: .activeChanged,
                line: active == options.to
                    ? "not switched: \(active) is already the active account"
                    : "not switched: the active account is \(active), not \(options.from)")
        case .targetUnavailable(let target):
            return SwitchAtOutcome(
                exit: .targetUnavailable,
                line: "not switched: \(options.from) reached \(reached(options, accounts)), but \(options.to) is at \(target.text)")
        }
    }

    /// Reads the list up to three times, unless cswap is missing or unsupported.
    func firstRead() -> Result<[Account], ReaderFailure> {
        var result = reader.accounts()
        for _ in 1..<Self.attempts {
            switch result {
            case .failure(.timedOut), .failure(.cswapError): break
            default: return result
            }
            sleep(Self.retryDelay)
            result = reader.accounts()
        }
        return result
    }

    /// A reset time stays valid when the percentage next to it is stale.
    func weeklyReset(of email: String, in accounts: [Account]) -> Date? {
        let account = accounts.first { $0.email == email }
        let window = account?.usage?.sevenDay ?? account?.lastGoodUsage?.sevenDay
        return window?.resetsAt.flatMap(AccountsBlock.parseDate).flatMap { $0 > now() ? $0 : nil }
    }

    // MARK: - Text

    static func announcement(_ options: SwitchAtOptions, _ until: Date) -> String {
        "will switch from \(options.from) to \(options.to) when \(options.from) reaches \(options.leave.text); "
            + "checking every \(Int(options.interval)) s until \(timestamp(until))"
    }

    private func statusLine(_ reading: Result<[Account], ReaderFailure>, _ options: SwitchAtOptions) -> String {
        switch reading {
        case .failure(let failure):
            return "no reading, still checking: \(failure.message)"
        case .success(let accounts):
            let line = "\(options.from) \(used(options.from, accounts)), \(options.to) \(used(options.to, accounts))"
            return accounts.contains { $0.active == true } ? line : line + "; cswap reports no active account"
        }
    }

    func used(_ email: String, _ accounts: [Account]) -> String {
        UsageReading(accounts.first { $0.email == email }, now: now()).text
    }

    /// At 100% the limit was reached, whatever the percentage shows.
    private func reached(_ options: SwitchAtOptions, _ accounts: [Account]) -> String {
        let shown = used(options.from, accounts)
        return options.at < LeaveCondition.lastHourLimit ? shown : "its limit, shown as \(shown)"
    }

    func limitNotReached(_ email: String, _ accounts: [Account], canReadLogs: Bool) -> String {
        "\(email) shows \(used(email, accounts)), but "
            + (canReadLogs ? "no request stopped by its limit was found yet" : "Claude Code's session logs cannot be read, so it stays")
    }

    /// Local time with its offset, e.g. 2026-01-31T14:00:00+08:00.
    public static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
}
