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
    static let retryDelay: TimeInterval = 5
    static let attempts = 3
    /// How long one `cswap switch` can run.
    static let switchTimeout = AccountSwitcher.timeout

    let reader: Reader
    let switcher: AccountSwitcher
    let now: () -> Date
    let sleep: (TimeInterval) -> Void
    let log: (String) -> Void
    /// The switches that count against frequent switching.
    let store: QueueStore
    /// Gets the notice of each switch that worked.
    let announce: (SwitchNotice) -> Void

    public init(
        reader: Reader = Reader(),
        switcher: AccountSwitcher = AccountSwitcher(),
        now: @escaping () -> Date = { Date() },
        sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) },
        log: @escaping (String) -> Void,
        store: QueueStore,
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
        // The user knows the numbers that the queue has shown, and this read can change them.
        let shown = store.queue?.shown
        if case .failure(let error) = store.readLimits() {
            return .failure(SwitchAtOutcome(exit: .cannotRead, line: "nothing is switched, because \(error.why); `queue stop` sets that file aside"))
        }
        switch named.dryRun ? reader.accounts() : firstRead() {
        case .failure(let failure):
            return .failure(SwitchAtOutcome(exit: .cannotRead, line: failure.message))
        case .success(let accounts):
            let options: SwitchAtOptions
            switch named.resolved(in: accounts, shown: shown) {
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
            if let earliest = store.earliestSwitch(now()) { return SwitchAtOutcome(exit: .wouldWait, line: "would keep waiting: \(QueueText.tooEarly(earliest))") }
            return SwitchAtOutcome(exit: .switched, line: "would switch: to \(options.to) now (\(status))")
        case .waitForTarget:
            return SwitchAtOutcome(
                exit: .wouldWait,
                line: "would keep waiting: \(status); it switches when the usage of \(options.to) is known and below \(AccountsBlock.formatPercent(options.leave.takesBelow))")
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
        var retry = RetryWait()
        /// The last one, in case it turns out to have worked.
        var start: Start?
    }

    /// One call of `cswap switch`, as it is known before it.
    private struct Start {
        /// The usage of `from`.
        let reached: String
        /// For running sessions.
        let notice: SwitchNotice
        /// Its line in the history. nil when it has certainly failed.
        var line: SwitchRecord?
    }

    private func watch(
        _ options: SwitchAtOptions, _ until: Date, firstReading: [Account], since: Date, _ limits: LimitErrorSearch
    ) -> SwitchAtOutcome {
        var failed = FailedAttempts()
        /// The start of this run by a clock that can be set back.
        var began = since
        /// The same for the limit errors that count.
        var errorsFrom = since, lastTurn = since
        func isTriedEnough() -> Bool {
            store.unknownAttempts(from: options.fromID, to: options.toID, since: began, now()) >= Queue.pauseAfter.switches
        }
        var waitingForTarget = false
        var errors = LimitErrors()
        /// What the last list says, and what else stood in the way of a switch then.
        var last: SwitchDecision? = decide(firstReading, options, .distantFuture)
        var needsLogin = needsLogin(firstReading, options)
        var lastWait = ""
        func deadline() -> SwitchAtOutcome {
            if let start = failed.start, let at = start.line?.confirmed {
                announce(start.notice)
                return SwitchAtOutcome(exit: .switched, line: QueueText.reported(options.to, at))
            }
            if failed.count > 0 {
                let times = failed.count == 1 ? "once" : "\(failed.count) times"
                return SwitchAtOutcome(
                    exit: .switchFailed, line: "switch failed: tried \(times) before \(Self.timestamp(until)); \(failed.last)")
            }
            return overdue(until, last, options, because: lastWait.isEmpty ? nil : lastWait, needsLogin: needsLogin)
        }
        var lastStatus = ""
        var pending: Result<[Account], ReaderFailure>? = .success(firstReading)
        while true {
            let turn = now()
            if lastTurn > turn { errorsFrom = min(errorsFrom, turn - LimitErrors.unseenClock) }
            lastTurn = turn
            let ended = now() >= until
            if ended, failed.count == 0 { return deadline() }

            // Each read creates Foundation process and pipe objects; free them now, since this can run for days.
            let reading = pending ?? autoreleasepool { reader.inBackground.accounts() }
            pending = nil
            if case .success(let accounts) = reading, failed.count > 0, let outcome = outcome(of: failed.start, accounts, options) { return outcome }
            if ended { return deadline() }

            var pause = options.interval ?? LookTimes.near.every
            let decision = (try? reading.get()).map { decide($0, options, until, errors) }
            last = (try? reading.get()).map { decide($0, options, .distantFuture, errors) }
            if case .success(let accounts) = reading { needsLogin = self.needsLogin(accounts, options) }
            var status = statusLine(reading, options)
            // The logs can be large, so they are read only when a limit error would decide.
            if decision == .waitForLimit, let accounts = try? reading.get() {
                let found = limits.look(since: errorsFrom, now: now())
                errors = errors.merging(found ?? LimitErrors(), now: now())
                // The look can take seconds, in which someone can switch by hand. So the accounts are read again before a switch.
                if decide(accounts, options, until, errors) != decision { continue }
                status += "; " + limitNotReached(options, accounts, canReadLogs: found != nil)
            }
            if status != lastStatus { log(status) }
            lastStatus = status

            if case .success(let accounts) = reading, let decision {
                if decision == .waitForTarget, !waitingForTarget {
                    log("\(options.from) reached \(reached(options, accounts)); waiting until \(needsLogin ? "\(options.to) is signed in again: `cswap login \(accounts.one(options.toID)?.number ?? 0)` \(QueueText.inTerminal)" : "the usage of \(options.to) is known")")
                }
                // The read itself can outlast `until`.
                if decision == .stop(.untilPassed) { return deadline() }
                waitingForTarget = decision == .waitForTarget
                switch decision {
                case .stop(let reason):
                    return stopped(reason, accounts, options, until)
                case .switchNow where failed.retry.blocks(now()):
                    break
                // Only now, when the next one would be due: until then a late success is still seen.
                case .switchNow where isTriedEnough():
                    return SwitchAtOutcome(exit: .switchFailed, line: QueueText.triedEnough(options.to))
                case .switchNow:
                    switch attempt(options, until, errors, after: failed) {
                    case .worked(let start): return switched(options, start)
                    case .changed(let newer):
                        pending = newer
                        continue
                    case .notYet(let why, let earliest):
                        if why != lastWait { log("waiting, because \(why)") }
                        lastWait = why
                        pause = min(pause, max(1, earliest?.timeIntervalSince(now()) ?? pause))
                    case .failed(let error, let start):
                        began = min(began, start.notice.at)
                        if error != failed.last { log("switch attempt failed: \(error)\(isTriedEnough() ? "" : "; trying again")") }
                        failed = FailedAttempts(count: failed.count + 1, last: error, retry: failed.retry.failing(at: now()), start: start)
                    }
                case .wait:
                    pause = options.interval ?? LookTimes.wait(distance(accounts.one(options.fromID), options))
                case .waitForLimit, .waitForTarget:
                    break
                }
            }
            sleep(min(pause, max(0, until.timeIntervalSince(now()))))
        }
    }

    private enum Attempted {
        case worked(Start), failed(String, Start)
        /// Nothing was switched, and the reason passes.
        case notYet(String, until: Date?)
        /// The list from right before the switch says something else.
        case changed(Result<[Account], ReaderFailure>)
    }

    private static let busy = "another process is changing the queue"

    /// Switches while no queue does, and not shortly after another switch. While this waited, someone can have switched,
    /// so it reads the list again and decides by that. The start is stored first: a switch with an unknown result counts
    /// too, also when this program is stopped before it knows the result.
    private func attempt(_ options: SwitchAtOptions, _ until: Date, _ errors: LimitErrors, after failed: FailedAttempts) -> Attempted {
        store.withLock(waiting: QueueSwitch.wait, creating: true) { () -> Attempted in
            if case .failure(let error) = store.readLimits() { return .notYet(error.why, until: nil) }
            if let earliest = store.earliestSwitch(now()) { return .notYet(QueueText.tooEarly(earliest), until: earliest) }
            let reader = reader.inBackground, reading = reader.accounts()
            guard case .success(let accounts) = reading, decide(accounts, options, until, errors) == .switchNow else { return .changed(reading) }
            var start = start(options, accounts, errors)
            let line = SwitchRecord(at: start.notice.at, from: options.fromID, to: options.toID, why: (start.notice.why ?? "`switch-at`") + SwitchRecord.unknown, by: .switchAt)
            if let error = store.put(line) {
                return .notYet("\(store.history.path) cannot be written: \(error)", until: nil)
            }
            if failed.count == 0 { log("running `cswap switch` for \(options.to)") }
            let result = switcher.attempt(options.toID, in: accounts, reader: reader, line: line, store: store, now: now)
            if let trouble = result.trouble { log("the history could not be completed: \(trouble)") }
            start.line = result.line
            return result.error.map { .failed($0, start) } ?? .worked(start)
        } ?? .notYet("\(Self.busy), or \(store.folder.path) cannot be written", until: nil)
    }

    /// What a list says about the last attempt, or nil when it says nothing new.
    private func outcome(of start: Start?, _ accounts: [Account], _ options: SwitchAtOptions) -> SwitchAtOutcome? {
        let line = start?.line
        guard accounts.uses(options.toID) else {
            guard line?.confirmed != nil, let active = accounts.active?.id, !active.isSame(as: options.toID) else { return nil }
            return SwitchAtOutcome(exit: .activeChanged, line: "switched, but then \(QueueText.byHand(options.to, AccountNames(accounts).name(active)))")
        }
        guard let line, line.confirmed == nil else { return switched(options, start) }
        guard line.explains(now()) else {
            return SwitchAtOutcome(exit: .switched, line: "\(options.to) is in use now; it is not known whether that was the switch at \(Self.timestamp(line.at)), so the history keeps its result as unknown")
        }
        if let error = store.withLock(waiting: QueueSwitch.wait, { store.put(line.worked(now()), inPlaceOf: line) }) ?? Self.busy { log("the history could not be completed: \(error)") }
        return switched(options, start)
    }

    private func start(_ options: SwitchAtOptions, _ accounts: [Account], _ errors: LimitErrors) -> Start {
        let time = now(), why = why(options, accounts, errors)
        return Start(
            reached: reached(options, accounts),
            notice: SwitchNotice(from: options.from, to: options.to, why: why, toUsed: used(options.toID, accounts), at: time,
                                 limits: LimitErrors.resets(of: accounts.one(options.fromID), now: time), fromAccount: options.fromID, toAccount: options.toID))
    }

    /// What the user has set for single accounts.
    private var limits: [AccountLimits.Entry] { (try? store.readLimits().get().accounts) ?? [] }

    private func decide(_ accounts: [Account], _ options: SwitchAtOptions, _ until: Date, _ errors: LimitErrors? = nil) -> SwitchDecision {
        SwitchDecision.decide(accounts: accounts, from: options.fromID, to: options.toID, at: options.leave, limits: limits, errors: errors, until: until, now: now())
    }

    /// Why this account is left now, for running sessions.
    private func why(_ options: SwitchAtOptions, _ accounts: [Account], _ errors: LimitErrors) -> String? {
        guard case .met(let reason) = options.leave.state(accounts.one(options.fromID), errors: errors, now()) else { return nil }
        return reason.text(options.from, used: used(options.fromID, accounts))
    }

    private func switched(_ options: SwitchAtOptions, _ start: Start?) -> SwitchAtOutcome {
        (start?.notice).map(announce)
        return SwitchAtOutcome(exit: .switched, line: "switched: \(options.to) is now active (\(options.from) reached \(start?.reached ?? ""))")
    }

    private func stopped(_ reason: SwitchDecision.Stop, _ accounts: [Account], _ options: SwitchAtOptions, _ until: Date) -> SwitchAtOutcome {
        switch reason {
        case .untilPassed:
            return overdue(until, decide(accounts, options, .distantFuture), options, needsLogin: needsLogin(accounts, options))
        case .activeChanged(let active):
            return SwitchAtOutcome(
                exit: .activeChanged,
                line: active.isSame(as: options.toID)
                    ? "not switched: \(options.to) is already the active account"
                    : "not switched: the active account is \(AccountNames(accounts).name(active)), not \(options.from)")
        case .targetUnavailable(let target):
            return SwitchAtOutcome(
                exit: .targetUnavailable,
                line: "not switched: \(options.from) reached \(reached(options, accounts)), but \(options.to) is at \(target.text)\(QueueText.ownLimit(limits.reached(by: accounts.one(options.toID), now())))")
        }
    }

    private func needsLogin(_ accounts: [Account], _ options: SwitchAtOptions) -> Bool { Login(accounts.one(options.toID), now()) == .expired }

    private func overdue(_ until: Date, _ last: SwitchDecision?, _ options: SwitchAtOptions, because why: String? = nil, needsLogin: Bool) -> SwitchAtOutcome {
        SwitchAtOutcome(exit: .untilPassed, line: SwitchDecision.overdue(until, last, from: options.from, to: options.to, at: options.leave, because: why, needsLogin: needsLogin))
    }

    /// Reads the list up to three times, unless cswap is missing or unsupported.
    func firstRead() -> Result<[Account], ReaderFailure> {
        var result = reader.accounts()
        for _ in 1..<Self.attempts {
            guard case .failure(let failure) = result, failure.mayPass else { return result }
            sleep(Self.retryDelay)
            result = reader.accounts()
        }
        return result
    }

    // MARK: - Text

    static func announcement(_ options: SwitchAtOptions, _ until: Date) -> String {
        "will switch from \(options.from) to \(options.to) when \(options.from) reaches \(options.leave.text); "
            + "checking \(options.interval.map { "every \(Int($0)) s" } ?? "every 1 to 10 minutes, more often near that,") until \(timestamp(until))"
    }

    /// From the window that is used more to where the account is left, or 0 when that is not known.
    private func distance(_ account: Account?, _ options: SwitchAtOptions) -> Double {
        guard case .known(let used) = UsageReading(account, now: now()) else { return 0 }
        return options.at - used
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
        date.formatted(Date.ISO8601FormatStyle(timeZoneSeparator: .colon, timeZone: .current))
    }
}
