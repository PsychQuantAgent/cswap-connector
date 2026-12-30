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
    usage: cswap-connector switch-at --from <account> --to <account> --at <pct>
                                     [--until <time>] [--interval <seconds>]
                                     [--background | --dry-run]
           cswap-connector switch-at --status | --cancel

    Waits until the active account --from has used --at percent of its 5-hour or
    7-day window, whichever is higher, then runs `cswap switch` for --to and ends. A
    5-hour window counts only when its reset is known and more than 1 hour away. If
    the usage of --to is unknown, it waits until it is known. If the switch fails, it
    tries again after 1, 2, 5 and then every 10 minutes, because frequent switching
    can get accounts flagged. For the same reason it comes at least 3 minutes after
    the last switch that this plugin made. The switch affects every Claude Code
    session on this machine. Per-model windows (such as Fable) are not counted.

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
      --interval    seconds between reads, 1 to 3600 (default: 60); with --background
                    at least 10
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
      4  not switched: --from is no longer the active account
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
    /// The switches that count against frequent switching. nil counts none.
    let store: QueueStore?
    /// Gets the notice of each switch that worked.
    let announce: (SwitchNotice) -> Void

    public init(
        reader: Reader = Reader(),
        switcher: AccountSwitcher = AccountSwitcher(),
        now: @escaping () -> Date = { Date() },
        sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        log: @escaping (String) -> Void,
        store: QueueStore? = nil,
        announce: @escaping (SwitchNotice) -> Void = { _ in }
    ) {
        self.reader = reader
        self.switcher = switcher
        self.now = now
        self.sleep = sleep
        self.log = log
        self.store = store
        self.announce = announce
    }

    public func run(_ options: SwitchAtOptions, limits: LimitErrorSearch) -> SwitchAtOutcome {
        let start = now()
        switch prepare(options) {
        case .failure(let outcome):
            return outcome
        case .success(let (options, until, accounts)):
            if options.dryRun { return dryRun(options, until, accounts) }
            log(Self.announcement(options, until))
            return watch(options, until, firstReading: accounts, since: start, limits)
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

    // MARK: - Steps

    private typealias Prepared = (options: SwitchAtOptions, until: Date, accounts: [Account])

    private func prepare(_ named: SwitchAtOptions) -> Result<Prepared, SwitchAtOutcome> {
        switch named.dryRun ? reader.accounts() : firstRead() {
        case .failure(let failure):
            return .failure(SwitchAtOutcome(exit: .cannotRead, line: failure.message))
        case .success(let accounts):
            let options: SwitchAtOptions
            switch named.resolved(in: accounts) {
            case .failure(let error): return .failure(SwitchAtOutcome(exit: .badArguments, line: error.message))
            case .success(let found): options = found
            }
            guard let until = options.until ?? accounts.one(options.fromID)?.weeklyReset(now()) else {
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
            if let earliest = store?.earliestSwitch(now()) { return SwitchAtOutcome(exit: .wouldWait, line: "would keep waiting: \(QueueText.tooEarly(earliest))") }
            return SwitchAtOutcome(exit: .switched, line: "would switch: to \(options.to) now (\(status))")
        case .waitForTarget:
            return SwitchAtOutcome(
                exit: .wouldWait,
                line: "would keep waiting: \(status); it switches when the usage of \(options.to) is known and below \(AccountsBlock.formatPercent(min(options.at, LeaveRule.full)))")
        case .wait, .waitForLimit:
            return SwitchAtOutcome(
                exit: .wouldWait, line: "would keep waiting: \(status); it switches at \(options.leave.text)"
                    + (options.at < LeaveRule.limit ? "" : ", so after at least one request has failed"))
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
        _ options: SwitchAtOptions, _ until: Date, firstReading: [Account], since: Date, _ limits: LimitErrorSearch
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
        var lastStatus = "", lastWait = ""
        var pending: Result<[Account], ReaderFailure>? = .success(firstReading)
        while true {
            let ended = now() >= until
            if ended, failed.count == 0 { return deadline() }

            // Each read creates Foundation process and pipe objects; free them now, since this can run for days.
            let reading = pending ?? autoreleasepool { reader.accounts() }
            pending = nil
            if case .success(let accounts) = reading, failed.count > 0, accounts.uses(options.toID) {
                _ = store?.withLock(waiting: QueueSwitch.wait) { failed.notice.map { record($0, options) } }
                return switched(options, failed.reached, failed.notice)
            }
            if ended { return deadline() }

            var pause = options.interval
            let decision = (try? reading.get()).map { decide($0, options, until, errors) }
            var status = statusLine(reading, options)
            // The logs can be large, so they are read only when a limit error would decide.
            if decision == .waitForLimit, let accounts = try? reading.get() {
                let found = limits.look(since: since, now: now())
                errors = errors.merging(found ?? LimitErrors(), now: now())
                // The look can take seconds, in which someone can switch by hand. So the accounts are read again before a switch.
                if decide(accounts, options, until, errors) != decision { continue }
                status += "; " + limitNotReached(options, accounts, canReadLogs: found != nil)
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
                    let notice = SwitchNotice(
                        from: options.from, to: options.to, why: why(options, accounts, errors),
                        toUsed: used(options.toID, accounts), at: now(), limits: LimitErrors.resets(of: accounts.one(options.fromID), now: now()),
                        fromAccount: options.fromID, toAccount: options.toID)
                    switch attempt(notice, options, accounts, isFirst: failed.count == 0) {
                    case .worked: return switched(options, reached(options, accounts), notice)
                    case .tooEarly(let why, let earliest):
                        if why != lastWait { log("waiting, because \(why)") }
                        lastWait = why
                        pause = min(pause, max(1, earliest?.timeIntervalSince(now()) ?? pause))
                    case .failed(let error):
                        if error != failed.last { log("switch attempt failed: \(error); trying again") }
                        failed.last = error
                        failed.count += 1
                        failed.reached = reached(options, accounts)
                        failed.notice = notice
                        failed.retry = failed.retry.failing(at: now())
                    }
                case .wait, .waitForLimit, .waitForTarget:
                    break
                }
            }
            sleep(min(pause, max(0, until.timeIntervalSince(now()))))
        }
    }

    private enum Attempted { case worked, failed(String), tooEarly(String, until: Date?) }

    /// Switches while no queue does, and not shortly after another switch.
    private func attempt(_ notice: SwitchNotice, _ options: SwitchAtOptions, _ accounts: [Account], isFirst: Bool) -> Attempted {
        let body = { () -> Attempted in
            if let earliest = store?.earliestSwitch(now()) { return .tooEarly(QueueText.tooEarly(earliest), until: earliest) }
            if isFirst { log("running `cswap switch` for \(options.to)") }
            if let error = switcher.attempt(options.toID, in: accounts, reader: reader).error { return .failed(error) }
            record(notice, options)
            return .worked
        }
        guard let store else { return body() }
        return store.withLock(waiting: QueueSwitch.wait, creating: true, body) ?? .tooEarly("another process is changing the queue, or \(store.folder.path) cannot be written", until: nil)
    }

    private func record(_ notice: SwitchNotice, _ options: SwitchAtOptions) {
        store?.add(SwitchRecord(at: notice.at, from: options.fromID, to: options.toID, why: notice.why ?? "`switch-at`", by: .switchAt, confirmed: now()))
    }

    private func decide(_ accounts: [Account], _ options: SwitchAtOptions, _ until: Date, _ errors: LimitErrors? = nil) -> SwitchDecision {
        SwitchDecision.decide(accounts: accounts, from: options.fromID, to: options.toID, at: options.leave, errors: errors, until: until, now: now())
    }

    /// Why this account is left now, for running sessions.
    private func why(_ options: SwitchAtOptions, _ accounts: [Account], _ errors: LimitErrors) -> String? {
        guard case .met(let reason) = options.leave.state(accounts.one(options.fromID), errors: errors, now()) else { return nil }
        return reason.text(options.from, used: used(options.fromID, accounts))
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
                line: active.isSame(as: options.toID)
                    ? "not switched: \(options.to) is already the active account"
                    : "not switched: the active account is \(AccountNames(accounts).name(active)), not \(options.from)")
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
            let line = "\(options.from) \(used(options.fromID, accounts)), \(options.to) \(used(options.toID, accounts))"
            return accounts.contains { $0.active == true } ? line : line + "; cswap reports no active account"
        }
    }

    private func used(_ id: AccountID, _ accounts: [Account]) -> String {
        UsageReading(accounts.one(id), now: now()).text
    }

    /// At 100% the limit was reached, whatever the percentage shows.
    private func reached(_ options: SwitchAtOptions, _ accounts: [Account]) -> String {
        let shown = used(options.fromID, accounts)
        return options.at < LeaveRule.limit ? shown : "its limit, shown as \(shown)"
    }

    private func limitNotReached(_ options: SwitchAtOptions, _ accounts: [Account], canReadLogs: Bool) -> String {
        "\(options.from) shows \(used(options.fromID, accounts)), but "
            + (canReadLogs ? "no request stopped by its limit was found yet" : "Claude Code's session logs cannot be read, so it stays")
    }

    /// Local time with its offset, e.g. 2026-01-31T14:00:00+08:00.
    public static func timestamp(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = .current
        return formatter.string(from: date)
    }
}
