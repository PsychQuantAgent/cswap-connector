import Foundation

/// How long to wait until cswap is read again: the nearer the account in use is to a percentage at which something
/// happens, the shorter. More often than every minute shows nothing new, because cswap keeps each reading that long.
enum LookTimes {
    static let near: (points: Double, every: TimeInterval) = (5, 60), closer: (points: Double, every: TimeInterval) = (15, 120)
    static let far: TimeInterval = 600
    /// The usage is not known, so neither is the distance.
    static let unknown: TimeInterval = 120
    /// launchd starts a look every minute, a little earlier or later.
    static let tolerance: TimeInterval = 10

    /// `distance` in percentage points. nil: nothing happens at a percentage.
    static func wait(_ distance: Double?) -> TimeInterval {
        guard let distance else { return far }
        return distance <= near.points ? near.every : distance <= closer.points ? closer.every : far
    }
}

extension Queue {
    /// The time from a read to the next one. An interval that the user named for a `switch-at` holds.
    func lookWait(_ now: Date) -> TimeInterval {
        if let every { return every }
        guard let current else { return LookTimes.far }
        guard let used7d = current.used7d else { return LookTimes.unknown }
        let leave = leave(current, now), leaves = rules.goOnWithoutAnswer
        // In its last hour the week may be used up, unless the account has a limit for that hour. Only that one is asked about.
        let isLastHour = isLastHour(current, now), lastHour = ownLimit(current, now)?.lastHour
        let asks = isSingleSwitch ? [] : asksAt(current, now).filter { !isLastHour || $0 == lastHour }
        var distances = Self.distances(used7d, asks: asks, leaves: leaves ? weekLeaves(current, now) : nil)
        if let used5h = current.used5h, let reset = current.resets5hAt, reset > now + LeaveRule.hour {
            distances += Self.distances(used5h, asks: isSingleSwitch ? [] : [Point.late], leaves: leaves ? leave.fiveHours ?? leave.percent : nil)
        }
        return LookTimes.wait(distances.min())
    }

    /// To each percentage that is still to come. Where the account is left, it is 0 until it has been left.
    private static func distances(_ used: Double, asks: [Double], leaves: Double?) -> [Double] {
        asks.filter { $0 > used }.map { $0 - used } + (leaves.map { [max(0, $0 - used)] } ?? [])
    }

    private func isLastHour(_ current: Entry, _ now: Date) -> Bool { current.resetsAt.map { $0 <= now + LeaveRule.hour } ?? false }

    /// The percentage of the week at which a queue that goes on leaves the account.
    private func weekLeaves(_ current: Entry, _ now: Date) -> Double {
        let leave = leave(current, now)
        return isLastHour(current, now) && !leave.exact ? LeaveRule.limit : leave.percent
    }

    /// Whether the last reading is old enough for the next one.
    func isLookDue(_ now: Date) -> Bool {
        guard let readAt, readAt <= now, attempt == nil else { return true }
        return now >= readAt + lookWait(now)
    }

    /// The same for a look in the background. Only such a look switches, so readings of others must not keep it away.
    func isStepDue(_ now: Date) -> Bool {
        // launchd keeps to an interval that the user named.
        if every != nil || until.map({ $0 <= now }) ?? false { return true }
        guard let readAt, readAt <= now, attempt == nil || attempt?.failed != nil else { return true }
        if isToBeLeft(now) { return lookedAt.map { $0 > now || now >= $0 + LookTimes.near.every } ?? true }
        return now >= readAt + lookWait(now)
    }

    /// Whether the stored usage has reached what makes the queue leave the account. The limit itself is looked up in the logs from 99%.
    private func isToBeLeft(_ now: Date) -> Bool {
        guard let current else { return false }
        func reached(_ used: Double?, _ percent: Double) -> Bool { used.map { $0 >= min(percent, LeaveRule.limit - 1) } ?? false }
        let leave = leave(current, now)
        return reached(current.used7d, weekLeaves(current, now))
            || (current.resets5hAt ?? .distantPast) > now + LeaveRule.hour && reached(current.used5h, leave.fiveHours ?? leave.percent)
    }
}
