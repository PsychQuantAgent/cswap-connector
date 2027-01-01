import Foundation

/// The reasons to ask the user, and the one reason for which a queue that goes on switches by itself.
extension Queue {
    enum Point {
        /// Asked about for each account in use, in the week and in the 5 hours.
        static let late = 95.0
        /// Hours before the reset of an account that is not in use, and its name in `Entry.asked`.
        static let expiring: [(hours: Double, name: String)] = [(48, "2 days"), (24, "1 day"), (12, "12 hours")]
    }

    /// The question that is due now, or nil. Marks everything that has been passed as asked, so that one question is enough.
    /// Without an account to go to nothing is asked and nothing is marked.
    mutating func ask(_ now: Date) -> Question? {
        guard state == .running, !isSingleSwitch, let current, let next = next(now) else { return nil }
        let week = isWeekDue(current, now)
        let five = isFiveHourDue(current, now)
        let expiring = accounts.filter { !isInUse($0) && obstacle(of: $0, now) == nil }
            .compactMap { entry in dueExpiry(of: entry, before: current, now).map { (entry, $0) } }

        let text: String, to: Entry
        if week {
            (text, to) = (QueueText.used(self, current, next, now), next)
        } else if five {
            (text, to) = (QueueText.usedFiveHours(self, current, next, now), next)
        } else if let (entry, _) = expiring.first {
            (text, to) = (QueueText.expiring(self, entry, current, now), entry)
        } else {
            return nil
        }
        if let index = index(of: inUse) {
            if week { accounts[index].askedAt = current.used7d }
            if five { accounts[index].asked5h = current.resets5hAt }
        }
        for (entry, points) in expiring { index(of: entry.id).map { accounts[$0].asked.formUnion(points) } }
        let question = Question(at: now, to: to.id, text: text + QueueText.loginEnds(to, self, now), about: week ? .week : five ? .fiveHours : .expiry)
        self.question = question
        return question
    }

    /// The account in use is at its own limit, and no other one can be taken. Without this line it would go on beyond the
    /// limit without a word. It comes once for each limit, and the question stays open for when an account is free.
    mutating func tellStuck(_ now: Date) -> String? {
        guard state == .running, !isSingleSwitch, let index = index(of: inUse), next(now) == nil, let used = accounts[index].used7d,
              let own = ownLimit(accounts[index], now)?.percent(reset: accounts[index].resetsAt, now), own < LeaveRule.limit, used >= own, accounts[index].toldAt != own else { return nil }
        accounts[index].toldAt = own
        return QueueText.stuck(self, accounts[index], own, now)
    }

    /// The percentages of the week that are asked about, in rising order. The last one is where the account is left.
    /// There a queue that goes on switches instead, and the limit itself is no percentage.
    /// Without an entry they are those of an account that has no limit of its own.
    func asksAt(_ entry: Entry?, _ now: Date) -> [Double] {
        let last = entry.map { leave($0, now).percent } ?? rules.leaveAt
        return Set([rules.askAt, Point.late, last]).filter { $0 <= last && $0 < LeaveRule.limit && !(rules.goOnWithoutAnswer && $0 == last) }.sorted()
    }

    /// In its last hour the quota of a week may be used up.
    private func isWeekDue(_ entry: Entry, _ now: Date) -> Bool {
        guard let used = entry.used7d else { return false }
        let isLastHour = (entry.resetsAt ?? .distantFuture) <= now + LeaveRule.hour
        // Unless the user named a limit for that hour. An earlier point says nothing any more.
        let last = isLastHour ? ownLimit(entry, now)?.lastHour : nil
        return asksAt(entry, now).contains { (!isLastHour || $0 == last) && $0 > entry.askedAt ?? 0 && $0 <= used }
    }

    private func isFiveHourDue(_ entry: Entry, _ now: Date) -> Bool {
        guard let used = entry.used5h, used >= Point.late, let reset = entry.resets5hAt, reset > now + LeaveRule.hour else { return false }
        return entry.asked5h.map { abs($0.timeIntervalSince(reset)) > Self.sameReset } ?? true
    }

    /// The points that this unused account has passed, or nil when the latest one was asked about or its quota does not expire first.
    private func dueExpiry(of entry: Entry, before current: Entry, _ now: Date) -> Set<String>? {
        guard let reset = entry.resetsAt, let other = current.resetsAt, reset + Self.sameReset < other else { return nil }
        let passed = entry.passedPoints(now)
        guard let latest = passed.last, !entry.asked.contains(latest) else { return nil }
        return Set(passed)
    }

    // MARK: - Without an answer

    enum Due: Equatable {
        case nothing
        /// Only the limit itself counts, so the session logs decide.
        case logs
        case switchTo(AccountID, why: String)
        case end(String)
    }

    /// What a queue that goes on does by itself. Quota that expires is a question, never a switch.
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
        let start = switches.last == inUseSince ? inUseSince + SwitchNotice.oldLogin : inUseSince
        // A line can be written a little after the time it bears.
        return max(start, (logsReadAt ?? .distantPast) - LimitErrors.tolerance)
    }
}

extension Queue.Entry {
    /// The points before the reset of this account that have passed, the latest one last.
    func passedPoints(_ now: Date) -> [String] {
        resetsAt.map { reset in Queue.Point.expiring.filter { reset <= now + $0.hours * 3600 }.map(\.name) } ?? []
    }
}
