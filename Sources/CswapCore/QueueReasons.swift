import Foundation

/// The reasons to ask the user, and the one reason for which a queue that goes on switches by itself.
extension Queue {
    enum Point {
        static let first = "first", second = "second"
        static let secondAt = 95.0
        /// Hours before the reset of an account that is not in use, and its name in `Entry.asked`.
        static let expiring: [(hours: Double, name: String)] = [(48, "2 days"), (24, "1 day"), (12, "12 hours")]
    }

    /// The question that is due now, or nil. Marks everything that has been passed as asked, so that one question is enough.
    /// Without an account to go to nothing is asked and nothing is marked.
    mutating func ask(_ now: Date) -> Question? {
        guard state == .running, !isSingleSwitch, let current, let next = next(now) else { return nil }
        let usage = duePoints(of: current, now)
        let five = isFiveHourDue(current, now)
        let expiring = accounts.filter { !isInUse($0) && $0.obstacle(now) == nil }
            .compactMap { entry in dueExpiry(of: entry, before: current, now).map { (entry, $0) } }

        let text: String, to: Entry
        if !usage.isEmpty {
            (text, to) = (QueueText.used(self, current, next, now), next)
        } else if five {
            (text, to) = (QueueText.usedFiveHours(self, current, next, now), next)
        } else if let (entry, _) = expiring.first {
            (text, to) = (QueueText.expiring(self, entry, current, now), entry)
        } else {
            return nil
        }
        if let index = index(of: inUse) {
            accounts[index].asked.formUnion(usage)
            if five { accounts[index].asked5h = current.resets5hAt }
        }
        for (entry, points) in expiring { index(of: entry.id).map { accounts[$0].asked.formUnion(points) } }
        let question = Question(at: now, to: to.id, text: text)
        self.question = question
        return question
    }

    /// In its last hour the quota of a week may be used up.
    private func duePoints(of entry: Entry, _ now: Date) -> Set<String> {
        guard let used = entry.used7d, (entry.resetsAt ?? .distantFuture) > now + LeaveRule.hour else { return [] }
        var passed: Set<String> = used >= rules.askAt ? [Point.first] : []
        if used >= max(Point.secondAt, rules.askAt) { passed.insert(Point.second) }
        let due = passed.subtracting(entry.asked)
        return due
    }

    private func isFiveHourDue(_ entry: Entry, _ now: Date) -> Bool {
        guard let used = entry.used5h, used >= Point.secondAt, let reset = entry.resets5hAt, reset > now + LeaveRule.hour else { return false }
        return entry.asked5h.map { abs($0.timeIntervalSince(reset)) > Self.sameReset } ?? true
    }

    /// The points that this unused account has passed, or nil when the latest one was asked about or its quota does not expire first.
    private func dueExpiry(of entry: Entry, before current: Entry, _ now: Date) -> Set<String>? {
        guard let reset = entry.resetsAt, let other = current.resetsAt, reset + Self.sameReset < other else { return nil }
        let passed = Point.expiring.filter { reset <= now + $0.hours * 3600 }.map(\.name)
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
        if let until, now >= until { return .end(overdue(until)) }
        guard attempt == nil || attempt?.failed != nil, current != nil, let account = list.one(inUse), account.active == true else { return .nothing }
        let used = UsageReading(account, now: now).text
        switch rules.leave.state(account, errors: limitErrors, now) {
        case .notMet: return .nothing
        case .limitNotReached: return .logs
        case .met(let reason):
            guard !retry.blocks(now), earliestSwitch(now).map({ $0 <= now }) ?? true else { return .nothing }
            let why = reason.text(name(inUse), used: used)
            if isSingleSwitch { return singleSwitch(why, list, now) }
            let target = accounts.first { !isInUse($0) && $0.obstacle(now) == nil && ($0.used ?? 0) < rules.leaveAt }
            return target.map { .switchTo($0.id, why: why) } ?? .nothing
        }
    }

    /// The user named the one account to switch to: when it is full, there is nothing left to do.
    private func singleSwitch(_ why: String, _ list: [Account], _ now: Date) -> Due {
        guard let target = accounts.first(where: { !isInUse($0) }) else { return .nothing }
        if target.known == false { return .end("not switched: \(why), but \(name(target.id)) is no longer in cswap") }
        guard case .known(let used) = UsageReading(list.one(target.id), now: now) else { return .nothing }
        guard used < min(rules.leaveAt, LeaveRule.full) else { return .end("not switched: \(why), but \(name(target.id)) is at \(AccountsBlock.formatPercent(used))") }
        return .switchTo(target.id, why: why)
    }

    private func overdue(_ until: Date) -> String {
        if let error = attempt?.failed { return "switch failed: no attempt worked before \(SwitchAt.timestamp(until)); \(error)" }
        return "not switched: \(SwitchAt.timestamp(until)) passed before \(name(inUse)) reached \(rules.leave.text)"
    }

    static let betweenSwitches: TimeInterval = 180
    /// The time before which this queue makes no switch. One that may have worked without anyone having seen it counts too.
    func earliestSwitch(_ now: Date) -> Date? {
        [switches.last, openAttempt(now)?.at].compactMap { $0 }.max().map { $0 + Self.betweenSwitches }
    }

    /// Limit errors logged from here on can belong to the account in use. For about 30 seconds after a switch,
    /// sessions go on with the login of the account before.
    var countsErrorsFrom: Date {
        let start = switches.last == inUseSince ? inUseSince + SwitchNotice.oldLogin : inUseSince
        // A line can be written a little after the time it bears.
        return max(start, (logsReadAt ?? .distantPast) - LimitErrors.tolerance)
    }
}
