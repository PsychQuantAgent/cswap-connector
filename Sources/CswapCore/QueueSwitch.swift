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
         logs: SessionLogFolder, announce: @escaping @Sendable (SwitchNotice) -> String?, now: @escaping @Sendable () -> Date = { wholeSecond() }) {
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

    /// As the files keep it, so that a time in memory and the same one from a file are equal.
    static func wholeSecond() -> Date { Date(timeIntervalSinceReferenceDate: Date().timeIntervalSinceReferenceDate.rounded(.down)) }

    // MARK: - Looking, only with the lock

    static let wait: TimeInterval = 10
    static let busy = SwitchAtOutcome(exit: .agentFailed, line: "another process is changing the queue; try again")

    /// Brings the queue up to date. A switch that turns out to have worked is written down and told, whoever finds it.
    func look(_ stored: Queue, _ accounts: [Account], _ now: Date) -> (queue: Queue, trouble: String?) {
        var queue = stored
        // The history also has the switches of `switch-at`, and one that was found just before a crash.
        let last = store.lastSwitches(Queue.pauseAfter.switches)
        // Counted from its start while its result was unknown, one that was seen later is still one switch.
        let started = last.filter { $0.confirmed != nil && $0.confirmed != $0.at }.map(\.at)
        queue.switches = Set(queue.switches).subtracting(started).union(store.recentSwitches(now)).sorted()
        let line = store.line(of: queue.attempt)
        let (next, made) = queue.noting(accounts, now, line: line, last: last.last)
        guard let made else { return (next, nil) }
        if let line, line.confirmed == nil { store.put(line.worked(now), inPlaceOf: line) }
        return (next, tell(made, queue, next))
    }

    private func tell(_ made: Queue.Attempt, _ queue: Queue, _ next: Queue) -> String? {
        announce(SwitchNotice(from: queue.name(made.from), to: next.name(made.to), why: made.why, toUsed: made.toUsed, at: made.at, limits: made.limits,
                              fromAccount: made.from, toAccount: made.to))
    }

    /// Stores the queue and keeps its job up to date. Not from the job itself, which would end before it is there again,
    /// and not before `switch-at` has registered one.
    @discardableResult
    func commit(_ queue: Queue, before: Queue?) -> String? {
        let error = record(queue, before: before)
        if error == nil { refresh(queue) }
        return error
    }

    /// A program that knows no limits would switch without them, or take the job away because it cannot read the queue.
    private func refresh(_ queue: Queue) {
        if queue.needsAgent, queue.usesLimits { agent.refresh(every: queue.every) }
    }

    /// Stores the queue, and a report if it has just ended. Returns nil, or why nothing is stored.
    @discardableResult
    func record(_ queue: Queue, before: Queue?) -> String? {
        // What does not depend on the usage is told at the next break.
        let time = now()
        if queue == before, !queue.isStoredForOlder {
            // A look that has failed does not move the time of the next one, unless that has come.
            let next = queue.nextLook(time)
            if next == nil || store.isDue(time) || !store.hasNextLook { store.setNextLook(next) }
            return nil
        }
        let ends = queue.state == .ended && before?.state != .ended
        // First, so that a crash in between loses nothing.
        if ends { leave(queue, queue.stopped?.text ?? "", queue.stopped?.at ?? time) }
        if let error = store.save(queue) {
            if ends { reports.takeBack() }
            return "the queue cannot be stored: \(error)"
        }
        store.setNextLook(queue.nextLook(time))
        return nil
    }

    /// What stays of a queue that ends: a report if it goes round once.
    func leave(_ queue: Queue, _ why: String, _ time: Date) {
        if queue.once { reports.add("\(EndReports.heading) \(queue.title)\(EndReports.ended(time))\(why)") }
    }

    /// For a read of cswap that begins now, without the lock. Its list also brings the queue up to date, unless the queue
    /// changes until then: the list can be older than that change.
    public func updater() -> @Sendable ([Account]) -> Void {
        let seen = store.queue
        return { accounts in
            guard let seen else { return }
            _ = store.withLock(waiting: 0) { _ = update(seen, accounts) }
        }
    }

    /// Returns the queue as it is stored then.
    func update(_ seen: Queue, _ accounts: [Account]) -> Queue? {
        guard store.queue == seen, seen.state != .ended else { return store.queue }
        let next = look(seen, accounts, now()).queue
        return commit(next, before: seen) == nil ? next : seen
    }

    // MARK: - Switching

    /// `queue switch`: the user has agreed to this switch. `account` is what they named, or what the question named.
    public func answer(_ account: String) -> SwitchAtOutcome {
        store.withLock(waiting: Self.wait) { () -> SwitchAtOutcome in
            let stored: Queue
            switch store.read() {
            case .none: return SwitchAtOutcome(exit: .badArguments, line: QueueText.howToBegin)
            case .unreadable(let why): return Self.unreadable(why)
            case .queue(let queue): stored = queue
            }
            guard case .success(let accounts) = reader.accountsTwice() else {
                return SwitchAtOutcome(exit: .cannotRead, line: "nothing was switched, because cswap cannot be read now; \(QueueText.sameYes)")
            }
            let time = now()
            let queue = look(stored, accounts, time).queue
            guard accounts.active != nil else {
                commit(queue, before: stored)
                return Queue.no("cswap reports no active account, so it is not known which one would be left", .activeChanged)
            }
            switch queue.target(account, shown: stored.names, time) {
            case .failure(let refusal):
                commit(queue, before: stored)
                return refusal
            case .success(let id):
                let (next, outcome) = carryOut(queue, before: stored, accounts, to: id, why: "the user agreed to it", by: .answer, reader: reader)
                refresh(next)
                return outcome
            }
        } ?? (store.queue == nil ? SwitchAtOutcome(exit: .badArguments, line: QueueText.howToBegin) : Self.busy)
    }

    static func unreadable(_ why: String) -> SwitchAtOutcome {
        SwitchAtOutcome(exit: .cannotRead, line: "the queue is paused, because \(why). Nothing is switched. `queue stop` sets that file aside, and then a new queue can be set")
    }

    private func carryOut(_ queue: Queue, before: Queue?, _ accounts: [Account], to id: AccountID, why: String, by: SwitchRecord.Origin, reader: Reader) -> (queue: Queue, outcome: SwitchAtOutcome) {
        var next = queue
        let time = now(), name = queue.name(id)
        let attempt = Queue.Attempt(
            from: queue.inUse, to: id, at: time, why: why, by: by, toUsed: UsageReading(accounts.one(id), now: time).text,
            limits: LimitErrors.resets(of: accounts.one(queue.inUse), now: time))
        next.attempt = attempt
        // The line of one before it stays, when nobody knows its result: it counts.
        let line = SwitchRecord(attempt)
        // Without both on disk, a crash would make the queue take its own switch for one by hand.
        if let error = record(next, before: before) { return (queue, SwitchAtOutcome(exit: .agentFailed, line: "nothing was switched: \(error)")) }
        if let error = store.put(line) {
            record(queue, before: next)
            return (queue, SwitchAtOutcome(exit: .agentFailed, line: "nothing was switched: \(store.history.path) cannot be written: \(error)"))
        }
        // The result is looked for at the next break, also after a crash.
        func lookAtOnce() { if !next.isSingleSwitch { store.setNextLook(now()) } }
        lookAtOnce()

        let result = switcher.attempt(id, in: accounts, reader: reader, line: line, store: store, now: now)
        let started = next
        var trouble: String?
        if let after = result.accounts { (next, trouble) = look(next, after, now()) }
        if let failure = result.error, next.attempt != nil {
            if result.line == nil { next.fail(attempt, failure, now()) }
            record(next, before: started)
            if result.line != nil { lookAtOnce() }
            return (next, SwitchAtOutcome(exit: .switchFailed, line: result.line == nil ? "not switched: \(failure)"
                : "it is not known whether the switch to \(name) worked: \(failure). `queue show` looks again"))
        }
        let error = record(next, before: started)
        guard next.inUse == id else { return (next, SwitchAtOutcome(exit: .switchFailed, line: "not switched to \(name): \(next.name(next.inUse)) is in use now")) }
        var lines = ["switched: \(name) is in use now; all running sessions go on with it"]
        if let stopped = next.stopped, !stopped.told, next.state == .paused { lines.append("The queue is paused now, because \(stopped.text). To go on, \(QueueText.howTo("resume", "`queue resume`", next)).") }
        if next.state == .ended { lines.append("The queue has gone round once and has ended.") }
        lines += [trouble.map { "Running sessions are not told about it: \($0)." }, (error ?? result.trouble.map { "the history could not be completed: \($0)" }).map { "But \($0)." }].compactMap { $0 }
        return (next, SwitchAtOutcome(exit: .switched, line: lines.joined(separator: "\n")))
    }

    // MARK: - Without an answer

    /// One look that launchd starts. Returns whether the job has nothing to do any more.
    public func step() -> Bool {
        let seen = store.queue.flatMap { $0.needsAgent && $0.state == .running ? $0 : nil }
        if let seen, !seen.isStepDue(now() + LookTimes.tolerance) { return false }
        // It can take long, and a command of the user must not wait for it. So it is without the lock.
        let accounts = seen.map { _ in (try? reader.inBackground.accounts().get()) ?? [] }
        return store.withLock(waiting: Self.wait) { () -> Bool in
            guard let queue = store.queue, queue.needsAgent else { return true }
            guard queue.state == .running, let accounts else { return false }
            let reader = reader.inBackground
            if queue == seen { return !advance(queue, before: queue, accounts, isFromBefore: true, reader: reader).needsAgent }
            // What someone has stored meanwhile can be newer than the list, so that is not used.
            guard queue.isStepDue(now() + LookTimes.tolerance) else { return false }
            return !advance(queue, before: queue, (try? reader.accounts().get()) ?? [], reader: reader).needsAgent
        } ?? (store.queue?.needsAgent != true)
    }

    /// Brings the queue up to date with this list, and switches when it is due.
    /// `isFromBefore`: it was read without the lock, so it is read again before a switch or an end.
    func advance(_ stored: Queue, before: Queue?, _ first: [Account], isFromBefore: Bool = false, reader: Reader) -> Queue {
        var accounts = first, isFromBefore = isFromBefore
        var queue = accounts.isEmpty ? stored : look(stored, accounts, now()).queue
        if !accounts.isEmpty { queue.lookedAt = now() }
        // The clock can be set back, and its attempts count from here.
        if queue.isSingleSwitch, let attempt = queue.attempt { queue.inUseSince = min(queue.inUseSince, attempt.at) }
        func readAgain() {
            isFromBefore = false
            accounts = (try? reader.accounts().get()) ?? []
            if !accounts.isEmpty { queue = look(queue, accounts, now()).queue }
        }
        if queue.due(accounts, now()) == .logs {
            let time = now()
            if let found = LimitErrorSearch(folder: logs).look(since: queue.countsErrorsFrom, now: time) {
                queue.limitErrors = queue.limitErrors.merging(found, now: time)
                queue.logsReadAt = time
            }
            // That can take seconds, in which someone can switch by hand. Without a new list there is no switch in this look.
            if !queue.limitErrors.isEmpty { readAgain() }
        }
        // The end time of a `switch-at` does not depend on the list.
        if isFromBefore, queue.until.map({ now() < $0 }) ?? true {
            switch queue.due(accounts, now()) {
            case .switchTo, .end: readAgain()
            case .nothing, .logs: break
            }
        }
        switch queue.due(accounts, now()) {
        case .nothing, .logs: break
        case .end(let text):
            if let attempt = queue.attempt, let at = store.line(of: attempt)?.confirmed {
                _ = tell(attempt, queue, queue)
                queue.stop(QueueText.reported(queue.name(attempt.to), at), now())
            } else {
                queue.stop(text, now())
            }
        case .switchTo(let id, _) where queue.isSingleSwitch && store.unknownAttempts(from: queue.inUse, to: id, by: .queue, since: queue.inUseSince, now()) >= Queue.pauseAfter.switches:
            queue.stop(QueueText.triedEnough(queue.name(id)), now())
        case .switchTo(let id, let why): return carryOut(queue, before: before, accounts, to: id, why: why, by: .queue, reader: reader).queue
        }
        record(queue, before: before)
        return queue
    }
}

extension Queue {
    /// For a report.
    var title: String {
        isSingleSwitch ? "the switch \(singleText)" : "the queue of \(accounts.map { name($0.id) }.joined(separator: ", ")) that goes round once"
    }

    /// Of a queue from `switch-at`. After the switch only the target is left.
    var singleText: String {
        let to = name(accounts.last?.id ?? inUse)
        return (accounts.count > 1 ? "from \(name(accounts[0].id)) to \(to)" : "to \(to)") + " at \(rules.leave.text)"
    }

    /// The account that the user means, or why no switch to it is made now.
    func target(_ text: String, shown: AccountNames, _ now: Date) -> Result<AccountID, SwitchAtOutcome> {
        if let closed { return .failure(closed) }
        let id: AccountID
        switch names.find(text, shown: shown) {
        case .failure(.unclear(let why)): return .failure(Self.no("\(text) \(why)", .badArguments))
        case .failure(.unknown): id = AccountID(email: text)
        case .success(let found): id = found
        }
        return refusal(of: id, now).map { .failure($0) } ?? .success(id)
    }

    static func no(_ why: String, _ exit: SwitchAtExit = .targetUnavailable) -> SwitchAtOutcome { SwitchAtOutcome(exit: exit, line: "not switched: \(why)") }

    /// Why this queue makes no switch at all now, or nil.
    private var closed: SwitchAtOutcome? {
        func no(_ why: String) -> SwitchAtOutcome { Self.no(why, .activeChanged) }
        guard state != .ended else { return no("the queue has ended; set a new one with `queue set`") }
        guard state == .running else { return no("the queue is paused, because \(stopped?.text ?? "it was stopped"); to go on, \(QueueText.howTo("resume", "`queue resume`", self))") }
        guard !isSingleSwitch else { return no("a switch from `switch-at` is waiting; end it with `switch-at --cancel` first") }
        return nil
    }

    /// Why the user's switch to this account is not made now, or nil.
    func refusal(of id: AccountID, _ now: Date) -> SwitchAtOutcome? {
        func no(_ why: String, _ exit: SwitchAtExit = .targetUnavailable) -> SwitchAtOutcome { Self.no(why, exit) }
        if let closed { return closed }
        let name = name(id)
        guard let entry = index(of: id).map({ accounts[$0] }) else { return no("\(name) is not in the queue; add it with `queue add \(shellWord(name))`", .badArguments) }
        guard !isInUse(entry) else { return no("\(name) is in use already", .activeChanged) }
        if let attempt, attempt.failed == nil { return no("the switch to \(self.name(attempt.to)) from \(SwitchAt.timestamp(attempt.at)) may still be running; try again in 2 minutes", .switchFailed) }
        if let refusal = cannotBeTaken(entry, now) { return refusal }
        if let earliest = earliestSwitch, earliest > now { return no(QueueText.tooEarly(earliest), .switchFailed) }
        return nil
    }

    /// Why this account is not taken although the user names it, or nil. Waiting does not count: that is over in a few minutes.
    private func cannotBeTaken(_ entry: Entry, _ now: Date) -> SwitchAtOutcome? {
        func no(_ why: String) -> SwitchAtOutcome { Self.no(why) }
        let name = name(entry.id)
        if entry.known == false { return no("\(name) is not in cswap any more") }
        if entry.needsLogin == true { return no("\(name) has to be signed in again: \(QueueText.signIn(entry.id, self)) \(QueueText.inTerminal)") }
        guard let used = entry.used, entry.used7d != nil else { return no("the usage of \(name) is unknown now") }
        guard used < LeaveRule.full else { return no("\(name) has used \(AccountsBlock.formatPercent(used))") }
        // Below that the user's own choice counts, unless the queue would undo it by itself.
        let rule = leave(entry, now)
        guard !rules.goOnWithoutAnswer || (entry.used7d ?? 0) < rule.takesBelow && (entry.used5h ?? 0) < rule.takesFiveHoursBelow else {
            return no("\(name) has used \(AccountsBlock.formatPercent(used)), and the queue would leave it again by itself, because it leaves "
                + (ownLimit(entry, now) == nil ? "an account at \(AccountsBlock.formatPercent(rules.leaveAt))" : "this account at \(AccountsBlock.formatPercent(rule.percent)) of its week and \(AccountsBlock.formatPercent(rules.leaveAt)) of its 5 hours"))
        }
        return nil
    }

    /// The other accounts that `queue switch` takes when the user names them, also when the queue does not offer them.
    func canBeNamed(_ now: Date) -> [Entry] { accounts.filter { !isInUse($0) && cannotBeTaken($0, now) == nil } }
}

extension Date {
    /// The next full minute, so that a time without seconds is not too early.
    var roundedUp: Date { Date(timeIntervalSinceReferenceDate: (timeIntervalSinceReferenceDate / 60).rounded(.up) * 60) }
}
