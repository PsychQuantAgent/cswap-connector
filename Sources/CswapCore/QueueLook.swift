import Foundation

/// What a look does with the queue: a function of the stored queue, one account list and the time.
extension Queue {
    static let week: TimeInterval = 7 * 86400
    /// Reset times that differ by less are the same, or belong together.
    static let sameReset: TimeInterval = 3600
    /// How long after a failure a switch to the same account still counts as the one that failed.
    static let lateSwitch: TimeInterval = 600
    static let pauseAfter = (switches: 3, time: TimeInterval(3600))

    /// The queue after a successful read, and the attempt that turned out to have worked, if there was one.
    func noting(_ list: [Account], _ now: Date) -> (queue: Queue, made: Attempt?) {
        guard state != .ended else { return (self, nil) }
        var next = self, made: Attempt?
        // No active account means that cswap could not tell, not that someone switched.
        if let active = list.first(where: { $0.active == true })?.email {
            if active != inUse {
                if let attempt, attempt.to == active, attempt.failed == nil || now < attempt.at + Self.lateSwitch {
                    made = attempt
                    next.confirm(attempt)
                } else {
                    next.followHand(to: active, now)
                }
            } else if let attempt, attempt.failed == nil, now >= attempt.at + SwitchAt.switchTimeout {
                next.fail(attempt, "it was interrupted", now)
            }
        }
        next.readAt = now
        next.update(with: list, now)
        return (next, made)
    }

    // MARK: - Which account is in use

    /// A switch of the queue has worked.
    mutating func confirm(_ attempt: Attempt) {
        use(attempt.to, since: attempt.at)
        switches = switches.filter { $0 > attempt.at - Self.pauseAfter.time } + [attempt.at]
        retry = RetryWait()
        // It was taken with this usage, so only the later question is of use.
        if let index = index(of: attempt.to), (accounts[index].used7d ?? 0) >= rules.askAt { accounts[index].asked.insert(Point.first) }
        if once { accounts.removeAll { $0.email == attempt.from } }
        if once, accounts.count == 1 {
            stop("switched: \(attempt.to) is now active, because \(attempt.why)", attempt.at)
        } else if switches.count >= Self.pauseAfter.switches {
            stop("this was switch \(switches.count) within an hour, and frequent switching can get accounts flagged", attempt.at)
        }
    }

    /// Someone switched with cswap. The queue never switches back.
    private mutating func followHand(to active: String, _ now: Date) {
        let left = inUse
        use(active, since: now)
        guard state == .running else { return }
        stop(once ? "not switched: the active account is \(active), not \(left)" : "the account in use was changed by hand, from \(left) to \(active)", now)
    }

    private mutating func use(_ email: String, since: Date) {
        inUse = email
        inUseSince = since
        attempt = nil
        question = nil
        limitErrors = LimitErrors()
        logsReadAt = nil
    }

    /// Where another queue pauses, one that goes round once ends.
    mutating func stop(_ text: String, _ now: Date) {
        state = once ? .ended : .paused
        stopped = Notice(at: now, text: text)
        question = nil
    }

    mutating func fail(_ attempt: Attempt, _ error: String, _ now: Date) {
        self.attempt = attempt
        self.attempt?.failed = error
        retry = retry.failing(at: now)
    }

    func index(of email: String) -> Int? { accounts.firstIndex { $0.email == email } }

    // MARK: - Usage and resets

    private mutating func update(with list: [Account], _ now: Date) {
        var over: [(email: String, at: Date)] = []
        var unexpected = false
        for index in accounts.indices {
            let account = list.first { $0.email == accounts[index].email }
            accounts[index].read(account, now)
            let reset = account?.weeklyReset(now)
            guard let old = accounts[index].resetsAt else {
                accounts[index].resetsAt = reset
                continue
            }
            switch Self.compare(old, reset, now) {
            case .same: accounts[index].resetsAt = reset ?? old
            case .over(let new):
                over.append((accounts[index].email, old))
                accounts[index].begin(new)
            case .unexpected:
                unexpected = true
                accounts[index].begin(reset)
            }
        }
        for email in over.sorted(by: { $0.at < $1.at }).map(\.email) {
            guard let index = index(of: email) else { continue }
            accounts.append(accounts.remove(at: index))
            if email == inUse || email == question?.to { question = nil }
        }
        if unexpected, !isSingleSwitch { compareOrder(now) }
    }

    private enum Reset { case same, over(Date), unexpected }

    private static func compare(_ old: Date, _ new: Date?, _ now: Date) -> Reset {
        guard let new else {
            guard old <= now else { return .same }
            // cswap gives no time before the account is used again.
            return .over(old + (((now.timeIntervalSince(old)) / week).rounded(.down) + 1) * week)
        }
        let shift = new.timeIntervalSince(old)
        if abs(shift) <= sameReset { return .same }
        let weeks = (shift / week).rounded()
        return weeks >= 1 && abs(shift - weeks * week) <= sameReset ? .over(new) : .unexpected
    }

    private mutating func compareOrder(_ now: Date) {
        let proposed = Self.byReset(accounts).map(\.email)
        newOrder = proposed == emails ? nil : Notice(at: now, text: QueueText.newOrder(from: emails, to: proposed))
    }

    /// Accounts that reset together keep their order, and so do those without a known reset.
    static func byReset(_ accounts: [Entry]) -> [Entry] {
        accounts.reduce(into: []) { $0.insert($1, at: place(of: $1, in: $0)) }
    }

    /// Before the first account that resets later.
    static func place(of entry: Entry, in accounts: [Entry]) -> Int {
        guard let reset = entry.resetsAt else { return accounts.count }
        return accounts.firstIndex { ($0.resetsAt ?? .distantPast) > reset + sameReset } ?? accounts.count
    }

    /// Neighbours whose resets are too close to say which one is first.
    var together: [(String, String)] {
        let known = accounts.filter { $0.resetsAt != nil }.sorted { $0.resetsAt! < $1.resetsAt! }
        return zip(known, known.dropFirst()).filter { $1.resetsAt! <= $0.resetsAt! + Self.sameReset }.map { ($0.email, $1.email) }
    }

    // MARK: - The next look

    static let lookEvery: TimeInterval = 600

    /// nil when there is nothing to look for: a session then does not even start the program.
    func nextLook(_ now: Date) -> Date? {
        if untold != nil { return now }
        guard state == .running, !isSingleSwitch else { return nil }
        var copy = self
        return copy.ask(now) == nil ? now + Self.lookEvery : now
    }
}

extension Queue.Entry {
    /// Only what cswap reports as current counts.
    mutating func read(_ account: Account?, _ now: Date) {
        func used(_ path: KeyPath<Usage, UsageWindow?>) -> Double? {
            guard account?.usageStatus == "ok", let window = account?.usage?[keyPath: path] else { return nil }
            let reset = window.resetsAt.flatMap(AccountsBlock.parseDate) ?? .distantFuture
            return reset > now ? window.pct : nil
        }
        known = account != nil
        used7d = used(\.sevenDay)
        used5h = used(\.fiveHour)
        resets5hAt = account?.window(\.fiveHour, now)?.reset
    }

    /// A new 7-day window.
    fileprivate mutating func begin(_ reset: Date?) {
        resetsAt = reset
        asked = []
    }
}

extension Account {
    /// A reset time stays valid when the percentage next to it is stale.
    func weeklyReset(_ now: Date) -> Date? {
        (usage?.sevenDay ?? lastGoodUsage?.sevenDay)?.resetsAt.flatMap(AccountsBlock.parseDate).flatMap { $0 > now ? $0 : nil }
    }
}
