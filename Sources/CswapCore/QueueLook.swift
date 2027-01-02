import Foundation

/// What a look does with the queue: a function of the stored queue, one account list and the time.
extension Queue {
    static let week: TimeInterval = 7 * 86400
    /// Reset times that differ by less are the same, or belong together.
    static let sameReset: TimeInterval = 3600
    /// The error of an attempt of which nobody has seen the result.
    static let interrupted = "it was interrupted"
    static let pauseAfter = (switches: 3, time: TimeInterval(3600))

    /// The queue after a successful read, and the attempt that turned out to have worked, if there was one.
    /// `line`: what the history says about the attempt. `last`: the last switch in the history, whoever made it.
    func noting(_ list: [Account], _ now: Date, line: SwitchRecord?, last: SwitchRecord?) -> (queue: Queue, made: Attempt?) {
        guard state != .ended else { return (self, nil) }
        var next = self, made: Attempt?
        /// The account that a switch of the queue has left.
        var left: AccountID?
        next.followClock(now)
        next.nameAccounts(from: list)
        next.takeOverIdentities(from: list, now)
        // No active account means that cswap could not tell, not that someone switched.
        if let active = list.active?.id {
            // It is known that the attempt worked, so another account is in use because someone has changed it after that.
            if let attempt = next.attempt, line?.confirmed != nil, !active.isSame(as: attempt.to) { (next.inUse, left) = (attempt.to, attempt.from) }
            if !active.isSame(as: next.inUse) {
                if let attempt = next.attempt, let line, line.explains(now), list.uses(attempt.to), !Self.isOutdone(line, by: last) {
                    (made, left) = (attempt, attempt.from)
                    next.confirm(attempt, line.confirmed ?? now)
                } else {
                    next.follow(active, now, line, last)
                }
            } else if let attempt = next.attempt, attempt.failed == nil, now >= attempt.at + SwitchAt.switchTimeout {
                next.fail(attempt, Self.interrupted, now)
                // Nobody knows whether it worked, so it counts: the user can have switched back since.
                if line != nil, next.state == .running, !next.isSingleSwitch { next.pauseAfterMany(now) }
            }
            next.seenAt = now
            if !next.inUse.isSame(as: inUse) { next.changedAt = now }
        }
        next.readAt = now
        next.update(with: list, now)
        next.forgetReminder(now)
        // The user or the queue has just left it, so there is no reminder of what has passed.
        if let left, let index = next.index(of: left) { next.accounts[index].asked.formUnion(next.accounts[index].passedPoints(now)) }
        return (next, made)
    }

    // MARK: - Which account is which

    private mutating func nameAccounts(from list: [Account]) {
        let gone = names.all.filter { old in list.matching(old.id).isEmpty && (index(of: old.id) != nil || old.id.isSame(as: inUse)) }
        listed = list.map(ListedAccount.init) + gone.map { var old = $0; old.number = nil; return old }
    }

    /// A file from before has only the email addresses. Once two accounts have one of them, it is never known again which one was meant.
    private mutating func takeOverIdentities(from list: [Account], _ now: Date) {
        guard isUnclear != true else { return }
        if let unclear = (accounts.map(\.id) + [inUse]).first(where: { $0.organization == nil && Set(list.matching($0).map(\.id)).count > 1 }) {
            isUnclear = true
            if state == .running {
                stop("\(unclear.email) fits more than one account in cswap now, and the queue does not know which one is meant; set the order again with their numbers", now)
            }
            return
        }
        func known(_ id: AccountID) -> AccountID { id.organization == nil ? list.one(id)?.id ?? id : id }
        for index in accounts.indices { accounts[index].id = known(accounts[index].id) }
        inUse = known(inUse)
        if let attempt {
            self.attempt?.from = known(attempt.from)
            self.attempt?.to = known(attempt.to)
        }
    }

    // MARK: - Which account is in use

    /// A switch of the queue has worked.
    private mutating func confirm(_ attempt: Attempt, _ now: Date) {
        use(attempt.to, since: now)
        // Counted from its start while its result was unknown, it is still one switch.
        switches = Set(switches.filter { $0 > now - Self.pauseAfter.time && $0 != attempt.at } + [now]).sorted()
        retry = RetryWait()
        // It was taken with this usage, so only a later reminder is of use.
        if let index = index(of: attempt.to) { accounts[index].askedAt = accounts[index].used7d ?? accounts[index].askedAt }
        if once, let index = index(of: attempt.from) { accounts.remove(at: index) }
        if once, accounts.count == 1 {
            stop("switched: \(name(attempt.to)) is now active, because \(attempt.why)", now)
        } else if current == nil {
            stop("\(name(attempt.to)) is in use and is not in the queue", now)
        } else {
            pauseAfterMany(now)
        }
    }

    /// Pauses also for a switch of `switch-at` that the user has taken back: nothing else would show that it was the third.
    /// `counted`: the switches that the queue knew before, which do not pause it again after the user has resumed it.
    mutating func pauseAfterMany(_ last: [SwitchRecord], counted: [Date], _ now: Date) {
        guard state == .running, !isSingleSwitch else { return }
        let isNew = last.contains { $0.by == .switchAt && !counted.contains($0.at) && !counted.contains($0.confirmed ?? $0.at) }
        if isNew { pauseAfterMany(now) }
    }

    private mutating func pauseAfterMany(_ now: Date) {
        let recent = switches.filter { $0 > now - Self.pauseAfter.time }.count
        if recent >= Self.pauseAfter.switches { stop("cswap was told to switch \(recent) times within an hour, and frequent switching can get accounts flagged", now) }
    }

    /// Someone switched with cswap, or `switch-at` did. The queue never switches back.
    private mutating func follow(_ active: AccountID, _ now: Date, _ line: SwitchRecord?, _ last: SwitchRecord?) {
        let left = name(inUse), new = name(active), hasWorked = line?.confirmed != nil
        let byHistory = last.flatMap { explanation(by: $0, of: active, now) }
        // Once it has certainly failed it has no line. Otherwise it may be the reason.
        let mayHaveWorked = attempt?.failed == nil || line.map { $0.to.isSame(as: active) && $0.canBeReason(seen: lastSeen) } == true
        let tried = !hasWorked && mayHaveWorked ? attempt.map { name($0.to) } : nil
        use(active, since: now)
        guard state == .running else { return }
        if let byHistory, !isSingleSwitch || hasWorked { return stop(byHistory, now) }
        if let tried, line != nil { return stop(QueueText.unseen(new, tried), now) }
        stop(once && !hasWorked ? "not switched: the active account is \(new), not \(left)" : tried.map { "\(new) is in use after a switch to \($0)" } ?? QueueText.byHand(left, new), now)
    }

    /// `switch-at` reads the accounts right before its switch. So when that worked, an attempt from before with an unknown result had not.
    private static func isOutdone(_ line: SwitchRecord, by last: SwitchRecord?) -> Bool {
        guard let last, line.confirmed == nil, last.by == .switchAt, last.confirmed != nil else { return false }
        return last.at > line.at && last.from.isSame(as: line.from) && last.to.isSame(as: line.to)
    }

    /// A file of an older version has only `readAt`.
    private var lastSeen: Date? { seenAt ?? readAt }

    /// What to say when the last switch of the history is the reason that `active` is in use, or nil: one of `switch-at`, or
    /// one that an earlier queue has made.
    private func explanation(by last: SwitchRecord, of active: AccountID, _ now: Date) -> String? {
        guard last.from.isSame(as: inUse), last.to.isSame(as: active) else { return nil }
        // The file keeps whole seconds. One from before the account in use came is not the reason.
        let isSince = last.confirmed ?? last.at > inUseSince - 1, bySwitchAt = QueueText.bySwitchAt(name(inUse), name(active))
        if let confirmed = last.confirmed {
            // Someone has gone back when a look well after it still saw the account from before.
            let isTakenBack = lastSeen.map { $0 > confirmed + SwitchAt.switchTimeout } ?? false
            guard isSince, !isTakenBack else { return nil }
            return last.by == .switchAt ? bySwitchAt : QueueText.byEarlierQueue(name(active))
        }
        guard last.canBeReason(seen: lastSeen), changedAt.map({ last.at >= $0 }) ?? true else { return nil }
        guard last.by == .switchAt else { return QueueText.unseen(name(active), name(active)) }
        return isSince && last.explains(now) ? bySwitchAt : QueueText.unseenSwitchAt(name(active))
    }

    private mutating func use(_ id: AccountID, since: Date) {
        inUse = id
        inUseSince = since
        attempt = nil
        retry.told = nil
        limitErrors = LimitErrors()
        logsReadAt = nil
        errorsSince = nil
    }

    /// Where another queue pauses, one that goes round once ends.
    mutating func stop(_ text: String, _ now: Date) {
        state = once ? .ended : .paused
        stopped = Notice(at: now, text: text)
    }

    mutating func fail(_ attempt: Attempt, _ error: String, _ now: Date) {
        self.attempt = attempt
        self.attempt?.failed = error
        retry = retry.failing(at: now)
    }

    func index(of id: AccountID) -> Int? { accounts.firstIndex { $0.id == id } ?? accounts.firstIndex { $0.id.isSame(as: id) } }

    // MARK: - Usage and resets

    private mutating func update(with list: [Account], _ now: Date) {
        var over: Set<AccountID> = []
        var unexpected = false
        for index in accounts.indices {
            let account = list.one(accounts[index].id)
            accounts[index].read(account, now)
            accounts[index].known = !list.matching(accounts[index].id).isEmpty
            let reset = account?.weeklyReset(now)
            guard let old = accounts[index].resetsAt else {
                accounts[index].resetsAt = reset
                continue
            }
            switch Self.compare(old, reset, now) {
            case .same: accounts[index].resetsAt = reset ?? old
            case .over(let new):
                over.insert(accounts[index].id)
                accounts[index].begin(new)
            case .unexpected:
                unexpected = true
                accounts[index].begin(reset)
            }
        }
        // By the next reset, which is a week after the last one: after a long time without a look, several can have passed.
        let moved = Self.byReset(accounts.filter { over.contains($0.id) })
        accounts = accounts.filter { !over.contains($0.id) } + moved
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
        // Before its time, a reset is not over, even if the new one is a week later.
        return old <= now + LimitErrors.tolerance && weeks >= 1 && abs(shift - weeks * week) <= sameReset ? .over(new) : .unexpected
    }

    private mutating func compareOrder(_ now: Date) {
        let old = accounts.map(\.id), proposed = Self.byReset(accounts).map(\.id)
        newOrder = proposed == old ? nil : Notice(at: now, text: QueueText.newOrder(from: old.map(name), to: proposed.map(name)))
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
    var together: [(AccountID, AccountID)] {
        let known = accounts.filter { $0.resetsAt != nil }.sorted { $0.resetsAt! < $1.resetsAt! }
        return zip(known, known.dropFirst()).filter { $1.resetsAt! <= $0.resetsAt! + Self.sameReset }.map { ($0.id, $1.id) }
    }

    // MARK: - The next look

    /// How long a stored usage counts for a reminder, and how long the hooks wait after a read that failed.
    static let lookEvery: TimeInterval = 600

    /// nil when there is nothing to look for: a session then does not even start the program.
    func nextLook(_ now: Date) -> Date? {
        if untold != nil { return now }
        guard state == .running, !isSingleSwitch else { return nil }
        // After a read that failed, the wait begins now, whatever the old usage would say.
        guard isFresh(now), let readAt else { return now + Self.lookEvery }
        var copy = self
        return copy.remind(now) != nil || copy.tellStuck(now) != nil || copy.tellFailure(now) != nil || copy.remindOfLogins(now) != nil ? now : readAt + lookWait(now)
    }

    /// Whether the stored usage still counts for a reminder.
    func isFresh(_ now: Date) -> Bool { readAt.map { now < $0 + Self.lookEvery } ?? false }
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
        let login = Login(account, now)
        // A list that could not be read says nothing about the login.
        needsLogin = login == .expired || needsLogin == true && account?.usageStatus == "unavailable" ? true : nil
        loginEndsAt = if case .ends(let end)? = login { end } else { nil }
        isDisabled = account?.isDisabled == true ? true : nil
        used7d = used(\.sevenDay)
        used5h = used(\.fiveHour)
        resets5hAt = account?.window(\.fiveHour, now)?.reset
    }

    /// A new 7-day window.
    fileprivate mutating func begin(_ reset: Date?) {
        resetsAt = reset
        asked = []
        askedAt = nil
        toldAt = nil
    }
}

extension Account {
    /// A reset time stays valid when the percentage next to it is stale.
    func weeklyReset(_ now: Date) -> Date? { lastReset.flatMap { $0 > now ? $0 : nil } }
    /// Also one that has passed.
    var lastReset: Date? { (usage?.sevenDay ?? lastGoodUsage?.sevenDay)?.resetsAt.flatMap(AccountsBlock.parseDate) }
}
