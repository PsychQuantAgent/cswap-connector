import Foundation

/// What the user is told at a break, and the one reason for which the queue switches.
extension Queue {
    enum Point {
        /// From here on the 5 hours of an account are shown.
        static let late = 95.0
        /// Hours before the reset of an account that is not in use, and its name in `Entry.asked`.
        static let expiring: [(hours: Double, name: String)] = [(48, "2 days"), (24, "1 day"), (12, "12 hours")]
    }

    /// The reminders that are due now, in one text, or nil. Each comes once. It tells something and changes nothing:
    /// the switch comes at the limit, with a reminder or without one.
    mutating func remind(_ now: Date) -> String? {
        guard state == .running, !isSingleSwitch, let index = index(of: inUse) else { return nil }
        var texts: [String] = []
        let current = accounts[index]
        if let used = current.used7d, remindsAt(current, now).contains(where: { $0 > current.askedAt ?? 0 && $0 <= used }) {
            accounts[index].askedAt = used
            // At its limit it is left now. When that is not possible, `tellStuck` or `tellFailure` says so.
            let limit = weekLeaves(current, now)
            if used < limit || limit >= LeaveRule.limit { texts.append(QueueText.used(self, current, now)) }
        }
        for place in accounts.indices where obstacle(of: accounts[place], now) == nil {
            guard let points = dueExpiry(of: accounts[place], before: current, now) else { continue }
            accounts[place].asked.formUnion(points)
            texts.append(QueueText.expiring(self, accounts[place], current, now))
        }
        return texts.isEmpty ? nil : texts.joined(separator: " ")
    }

    /// The account in use is at the limit for its week, and no other one can be taken. Without this line it would go on beyond the
    /// limit without a word. It comes once for each limit.
    mutating func tellStuck(_ now: Date) -> String? {
        guard state == .running, !isSingleSwitch, let index = index(of: inUse), next(now) == nil, let used = accounts[index].used7d else { return nil }
        let limit = weekLeaves(accounts[index], now)
        guard limit < LeaveRule.limit, used >= limit, accounts[index].toldAt != limit else { return nil }
        accounts[index].toldAt = limit
        return QueueText.stuck(self, accounts[index], limit, now)
    }

    /// The switch at the limit has failed again and again, so the account in use goes on beyond its limit. It comes once, until
    /// a switch has worked.
    mutating func tellFailure(_ now: Date) -> String? {
        guard state == .running, !isSingleSwitch, let attempt, attempt.by == .queue, let error = attempt.failed, retry.keepsFailing, retry.told != true else { return nil }
        retry.told = true
        return QueueText.keepsFailing(self, attempt, error)
    }

    /// The percentages of the week at which the user wants a reminder, in rising order. From its limit on, the account is
    /// left, and that is told anyway.
    func remindsAt(_ entry: Entry, _ now: Date) -> [Double] {
        let limit = leave(entry, now).percent
        return (limits.of(entry.id)?.reminder?.at ?? []).filter { $0 < limit }.sorted()
    }

    /// The points that this unused account has passed, or nil when the user wants no reminder of them, when the latest one
    /// was told, or when its quota does not expire first.
    private func dueExpiry(of entry: Entry, before current: Entry, _ now: Date) -> Set<String>? {
        guard limits.of(entry.id)?.reminder?.beforeReset == true, !isInUse(entry) else { return nil }
        guard let reset = entry.resetsAt, let other = current.resetsAt, reset + Self.sameReset < other else { return nil }
        let passed = entry.passedPoints(now)
        guard let latest = passed.last, !entry.asked.contains(latest) else { return nil }
        return Set(passed)
    }

    // MARK: - The switch

    enum Due: Equatable {
        case nothing
        /// Only the limit itself counts, so the session logs decide.
        case logs
        case switchTo(AccountID, why: String)
        case end(String)
    }

    /// What the queue does now. Quota that expires is a reminder, never a reason to switch.
    func due(_ list: [Account], _ now: Date) -> Due {
        guard state == .running, rules.goOnWithoutAnswer else { return .nothing }
        if let until, now >= until { return .end(overdue(until, list, now)) }
        guard attempt == nil || attempt?.failed != nil, let current, let account = list.one(inUse), account.active == true else { return .nothing }
        let rule = leave(current, now), week = account.window(\.sevenDay, now)?.used
        // With a limit of its own, the higher window need not be the one that has reached its percentage.
        let reached = ownLimit(current, now) == nil ? nil : week ?? 0 >= rule.percent ? week : account.window(\.fiveHour, now)?.used ?? week
        let used = reached.map(AccountsBlock.formatPercent) ?? UsageReading(account, now: now).text
        switch rule.state(account, errors: limitErrors, now) {
        case .notMet: return .nothing
        case .limitNotReached: return .logs
        case .met(let reason):
            guard !retry.blocks(now), earliestSwitch.map({ $0 <= now }) ?? true else { return .nothing }
            let why = reason.text(name(inUse), used: used)
            if isSingleSwitch { return singleSwitch(why, list, now) }
            return next(now).map { .switchTo($0.id, why: why) } ?? .nothing
        }
    }

    /// The user named the one account to switch to: when it is full, there is nothing left to do.
    private func singleSwitch(_ why: String, _ list: [Account], _ now: Date) -> Due {
        guard let target = accounts.first(where: { !isInUse($0) }) else { return .nothing }
        if target.known == false { return .end("not switched: \(why), but \(name(target.id)) is no longer in cswap") }
        guard case .known(let used) = UsageReading(list.one(target.id), now: now) else { return .nothing }
        let own = ownLimit(target, now)?.percent(reset: target.resetsAt, now)
        guard used < rules.leave.takesBelow, own.map({ target.used7d ?? 0 < $0 }) ?? true else {
            return .end("not switched: \(why), but \(name(target.id)) is at \(AccountsBlock.formatPercent(used))\(QueueText.ownLimit(own.flatMap { target.used7d ?? 0 >= $0 ? $0 : nil }))")
        }
        return .switchTo(target.id, why: why)
    }

    private func overdue(_ until: Date, _ list: [Account], _ now: Date) -> String {
        if let attempt {
            guard let error = attempt.failed else { return QueueText.tried(attempt, name(attempt.to)) }
            return "switch failed: no attempt worked before \(SwitchAt.timestamp(until)); \(error)"
        }
        let to = accounts.first { !isInUse($0) }?.id ?? inUse
        let last = list.isEmpty ? nil : SwitchDecision.decide(accounts: list, from: inUse, to: to, at: rules.leave, limits: limits, errors: limitErrors, until: .distantFuture, now: now)
        return SwitchDecision.overdue(until, last, from: name(inUse), to: name(to), at: rules.leave,
                                      because: earliestSwitch.flatMap { $0 > now ? QueueText.tooEarly($0) : nil }, needsLogin: Login(list.one(to), now) == .expired)
    }

    static let betweenSwitches: TimeInterval = 180
    /// The time before which this queue makes no switch.
    var earliestSwitch: Date? { switches.last.map { $0 + Self.betweenSwitches } }

    /// Limit errors logged from here on can belong to the account in use. For about 30 seconds after a switch,
    /// sessions go on with the login of the account before.
    var countsErrorsFrom: Date {
        let since = errorsSince ?? inUseSince, start = switches.last == inUseSince ? since + SwitchNotice.oldLogin : since
        // A line can be written a little after the time it bears.
        return max(start, (logsReadAt ?? .distantPast) - LimitErrors.tolerance)
    }

    /// A clock that was set back would keep away the errors that come now, until it has passed the times from before.
    mutating func followClock(_ now: Date) {
        guard max(inUseSince, readAt ?? .distantPast, logsReadAt ?? .distantPast) > now else { return }
        errorsSince = min(errorsSince ?? inUseSince, now - LimitErrors.unseenClock)
        if let logsReadAt, logsReadAt > now { self.logsReadAt = nil }
    }
}

extension Queue.Entry {
    /// The points before the reset of this account that have passed, the latest one last.
    func passedPoints(_ now: Date) -> [String] {
        resetsAt.map { reset in Queue.Point.expiring.filter { reset <= now + $0.hours * 3600 }.map(\.name) } ?? []
    }
}
