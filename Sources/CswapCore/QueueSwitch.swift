import Foundation

/// Everything that changes the stored queue, for the command, the MCP server, the hooks and the background look.
///
/// Only `answer` and `step` switch an account: the first after the user agreed, the second when the user has set
/// the queue to go on without an answer.
public struct QueueSwitch: Sendable {
    let store: QueueStore
    let reader: Reader
    let switcher: AccountSwitcher
    let agent: QueueAgent
    let old: OldRegistration
    let reports: EndReports
    let logs: SessionLogFolder
    /// Tells the running sessions. Returns nil, or why they are not told.
    let announce: @Sendable (SwitchNotice) -> String?
    let now: @Sendable () -> Date

    init(store: QueueStore, reader: Reader, switcher: AccountSwitcher, agent: QueueAgent, old: OldRegistration, reports: EndReports,
         logs: SessionLogFolder, announce: @escaping @Sendable (SwitchNotice) -> String?, now: @escaping @Sendable () -> Date = { Date() }) {
        self.store = store
        self.reader = reader
        self.switcher = switcher
        self.agent = agent
        self.old = old
        self.reports = reports
        self.logs = logs
        self.announce = announce
        self.now = now
    }

    public init(dataRoot: URL, environment: [String: String], reader: Reader) {
        self.init(
            store: QueueStore(environment: environment), reader: reader, switcher: AccountSwitcher(),
            agent: QueueAgent(dataRoot: dataRoot, environment: environment, binary: Bundle.main.executablePath, cswap: ProcessRunner().resolve("cswap")?.path),
            old: OldRegistration(dataRoot: dataRoot, environment: environment),
            reports: EndReports(root: dataRoot, label: OldRegistration.label(environment)), logs: .standard(environment: environment),
            announce: { NoticeStore(root: dataRoot).write($0) })
    }

    // MARK: - Looking, only with the lock

    static let wait: TimeInterval = 10
    static let busy = SwitchAtOutcome(exit: .agentFailed, line: "another process is changing the queue; try again")

    /// Brings the queue up to date. A switch that turns out to have worked is written down and told, whoever finds it.
    func look(_ queue: Queue, _ accounts: [Account], _ now: Date) -> (queue: Queue, trouble: String?) {
        let (next, made) = queue.noting(accounts, now)
        guard let made else { return (next, nil) }
        store.add(SwitchRecord(at: made.at, from: made.from, to: made.to, why: made.why, by: made.by))
        return (next, announce(SwitchNotice(from: made.from, to: made.to, why: made.why, toUsed: made.toUsed, at: made.at, limits: made.limits)))
    }

    /// Stores the queue, and a report if it has just ended. Returns nil, or why nothing is stored.
    @discardableResult
    func commit(_ queue: Queue, before: Queue?) -> String? {
        // What does not depend on the usage is told at the next break.
        let time = now()
        if queue == before { store.setNextLook(queue.nextLook(time)); return nil }
        if let error = store.save(queue) { return "the queue cannot be stored: \(error)" }
        store.setNextLook(queue.nextLook(time))
        if queue.state == .ended, before?.state != .ended, let stopped = queue.stopped {
            reports.setAside()
            reports.write("\(EndReports.heading) \(queue.name) ended at \(SwitchAt.timestamp(stopped.at)): \(stopped.text)")
        }
        return nil
    }

    /// Any read of cswap by the plugin also brings the queue up to date, if nobody else does at this moment.
    public func note(_ accounts: [Account]) {
        guard store.queue != nil else { return }
        _ = store.withLock(waiting: 0) {
            guard let queue = store.queue, queue.state != .ended else { return }
            commit(look(queue, accounts, now()).queue, before: queue)
        }
    }

    // MARK: - Switching

    /// `queue switch`: the user has agreed to this switch.
    public func answer(_ email: String) -> SwitchAtOutcome {
        store.withLock(waiting: Self.wait) { () -> SwitchAtOutcome in
            let stored: Queue
            switch store.read() {
            case .none: return SwitchAtOutcome(exit: .badArguments, line: QueueText.howToBegin)
            case .unreadable(let why): return Self.unreadable(why)
            case .queue(let queue): stored = queue
            }
            guard case .success(let accounts) = reader.accounts() else {
                return SwitchAtOutcome(exit: .cannotRead, line: "nothing was switched, because cswap cannot be read now")
            }
            let time = now()
            let queue = look(stored, accounts, time).queue
            if let refusal = queue.refusal(of: email, time) {
                commit(queue, before: stored)
                return refusal
            }
            return carryOut(queue, before: stored, accounts, to: email, why: "the user agreed to it", by: .answer).outcome
        } ?? (store.queue == nil ? SwitchAtOutcome(exit: .badArguments, line: QueueText.howToBegin) : Self.busy)
    }

    static func unreadable(_ why: String) -> SwitchAtOutcome {
        SwitchAtOutcome(exit: .cannotRead, line: "the queue is paused, because \(why). Nothing is switched. `queue stop` sets that file aside, and then a new queue can be set")
    }

    private func carryOut(_ queue: Queue, before: Queue?, _ accounts: [Account], to email: String, why: String, by: SwitchRecord.Origin) -> (queue: Queue, outcome: SwitchAtOutcome) {
        var next = queue
        let time = now()
        let attempt = Queue.Attempt(
            from: queue.inUse, to: email, at: time, why: why, by: by, toUsed: UsageReading(accounts.first { $0.email == email }, now: time).text,
            limits: LimitErrors.resets(of: accounts.first { $0.email == queue.inUse }, now: time))
        next.attempt = attempt
        // Without this on disk, a crash would make the queue take its own switch for one by hand.
        if let error = commit(next, before: before) { return (queue, SwitchAtOutcome(exit: .agentFailed, line: "nothing was switched: \(error)")) }

        let result = switcher.attempt(email, reader: reader)
        let started = next
        var trouble: String?
        if let after = result.accounts { (next, trouble) = look(next, after, now()) }
        if let failure = result.error, next.attempt != nil {
            if result.isSettled { next.fail(attempt, failure, now()) }
            commit(next, before: started)
            return (next, SwitchAtOutcome(exit: .switchFailed, line: result.isSettled ? "not switched: \(failure)"
                : "it is not known whether the switch to \(email) worked: \(failure). `queue show` looks again"))
        }
        let error = commit(next, before: started)
        guard next.inUse == email else { return (next, SwitchAtOutcome(exit: .switchFailed, line: "not switched: \(next.inUse) is in use now")) }
        var lines = ["switched: \(email) is in use now; all running sessions go on with it"]
        if let stopped = next.stopped, !stopped.told, next.state == .paused { lines.append("The queue is paused now, because \(stopped.text). `queue resume` goes on.") }
        if next.state == .ended { lines.append("The queue has gone round once and has ended.") }
        lines += [trouble.map { "Running sessions are not told about it: \($0)." }, error.map { "But \($0)." }].compactMap { $0 }
        return (next, SwitchAtOutcome(exit: .switched, line: lines.joined(separator: "\n")))
    }

    // MARK: - Without an answer

    /// One look that launchd starts. Returns whether the job has nothing to do any more.
    public func step() -> Bool {
        store.withLock(waiting: Self.wait) { () -> Bool in
            guard let queue = store.queue, queue.needsAgent else { return true }
            guard queue.state == .running else { return false }
            return !advance(queue, before: queue).needsAgent
        } ?? (store.queue?.needsAgent != true)
    }

    /// Reads cswap, and switches when it is due.
    func advance(_ stored: Queue, before: Queue?, _ first: [Account]? = nil) -> Queue {
        var accounts = first ?? (try? reader.accounts().get()) ?? []
        var queue = accounts.isEmpty ? stored : look(stored, accounts, now()).queue
        if queue.due(accounts, now()) == .logs {
            let time = now()
            if let found = LimitErrorSearch(folder: logs).look(since: queue.countsErrorsFrom, now: time) {
                queue.limitErrors = queue.limitErrors.merging(found, now: time)
                queue.logsReadAt = time
            }
            // That can take seconds, in which someone can switch by hand.
            if !queue.limitErrors.isEmpty, let again = try? reader.accounts().get() {
                accounts = again
                queue = look(queue, again, now()).queue
            }
        }
        switch queue.due(accounts, now()) {
        case .nothing, .logs: break
        case .end(let text): queue.stop(text, now())
        case .switchTo(let email, let why): return carryOut(queue, before: before, accounts, to: email, why: why, by: .queue).queue
        }
        commit(queue, before: before)
        return queue
    }
}

extension Queue {
    /// For a report.
    var name: String {
        isSingleSwitch ? "the switch \(singleText)" : "the queue of \(emails.joined(separator: ", ")) that goes round once"
    }

    /// Of a queue from `switch-at`. After the switch only the target is left.
    var singleText: String {
        let to = accounts.last?.email ?? inUse
        return (accounts.count > 1 ? "from \(accounts[0].email) to \(to)" : "to \(to)") + " at \(rules.leave.text)"
    }

    /// Why the user's switch to this account is not made now, or nil.
    func refusal(of email: String, _ now: Date) -> SwitchAtOutcome? {
        func no(_ why: String, _ exit: SwitchAtExit = .targetUnavailable) -> SwitchAtOutcome { SwitchAtOutcome(exit: exit, line: "not switched: \(why)") }
        guard state != .ended else { return no("the queue has ended; set a new one with `queue set`", .activeChanged) }
        guard state == .running else { return no("the queue is paused, because \(stopped?.text ?? "it was stopped"); `queue resume` goes on", .activeChanged) }
        guard !isSingleSwitch else { return no("a switch from `switch-at` is waiting; end it with `switch-at --cancel` first", .activeChanged) }
        guard let entry = accounts.first(where: { $0.email == email }) else { return no("\(email) is not in the queue; add it with `queue add \(email)`", .badArguments) }
        guard email != inUse else { return no("\(email) is in use already", .activeChanged) }
        if let attempt, attempt.failed == nil { return no("the switch to \(attempt.to) from \(SwitchAt.timestamp(attempt.at)) may still be running; try again in 2 minutes", .switchFailed) }
        if entry.known == false { return no("\(email) is not in cswap any more") }
        guard let used = entry.used, entry.used7d != nil else { return no("the usage of \(email) is unknown now") }
        guard used < LeaveRule.full else { return no("\(email) has used \(AccountsBlock.formatPercent(used))") }
        if let earliestSwitch, earliestSwitch > now {
            return no("the last switch was less than 3 minutes ago, and frequent switching can get accounts flagged; it is possible from \(QueueText.format(earliestSwitch.roundedUp, "HH:mm"))", .switchFailed)
        }
        return nil
    }
}

extension Date {
    /// The next full minute, so that a time without seconds is not too early.
    var roundedUp: Date { Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.up) * 60) }
}
