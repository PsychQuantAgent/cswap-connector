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
        let isLastHour = current.resetsAt.map { $0 <= now + LeaveRule.hour } ?? false
        // In its last hour the week may be used up, and nothing is asked about it.
        let week = isLastHour && !leave.exact ? LeaveRule.limit : leave.percent
        var distances = Self.distances(used7d, asks: isSingleSwitch || isLastHour ? [] : asksAt(current, now), leaves: leaves ? week : nil)
        if let used5h = current.used5h, let reset = current.resets5hAt, reset > now + LeaveRule.hour {
            distances += Self.distances(used5h, asks: isSingleSwitch ? [] : [Point.late], leaves: leaves ? leave.fiveHours ?? leave.percent : nil)
        }
        return LookTimes.wait(distances.min())
    }

    /// To each percentage that is still to come. Where the account is left, it is 0 until it has been left.
    private static func distances(_ used: Double, asks: [Double], leaves: Double?) -> [Double] {
        asks.filter { $0 > used }.map { $0 - used } + (leaves.map { [max(0, $0 - used)] } ?? [])
    }

    /// Whether the last reading is old enough for the next one.
    func isLookDue(_ now: Date) -> Bool {
        guard let readAt, readAt <= now, attempt == nil else { return true }
        return now >= readAt + lookWait(now) || until.map { $0 <= now } ?? false
    }
}
