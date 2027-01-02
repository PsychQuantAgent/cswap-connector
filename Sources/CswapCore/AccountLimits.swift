import Foundation

/// How far one account may be used, by the time that is left before its weekly reset. Percentages of the 7-day window.
public struct AccountLimit: Codable, Equatable, Sendable {
    static let day: TimeInterval = 86400
    static let possible = 10.0...99.9

    /// Until 24 hours before the reset.
    let usual: Double
    let lastDay: Double
    let lastHour: Double

    /// A step that is not named is the one before it. In the last hour, what is left would be lost, so there it may be used up.
    init(_ usual: Double, lastDay: Double? = nil, lastHour: Double? = nil) {
        self.usual = usual
        self.lastDay = lastDay ?? usual
        self.lastHour = lastHour ?? LeaveRule.limit
    }

    /// The step that holds now. After the reset, or when it is not known, it is the usual one.
    func percent(reset: Date?, _ now: Date) -> Double {
        guard let reset, reset > now else { return usual }
        return reset <= now + LeaveRule.hour ? lastHour : reset <= now + Self.day ? lastDay : usual
    }

    /// The steps that are still to come and are higher than the one before.
    func rises(reset: Date?, _ now: Date) -> [(at: Date, to: Double)] {
        guard let reset, reset > now else { return [] }
        return [(reset - Self.day, usual, lastDay), (reset - LeaveRule.hour, lastDay, lastHour)].filter { $0.0 > now && $0.2 > $0.1 }.map { (at: $0.0, to: $0.2) }
    }

    /// Why this limit is not possible, or nil.
    var wrong: String? {
        let steps = [usual, lastDay, lastHour]
        guard steps.allSatisfy({ Self.possible.contains($0) || $0 == LeaveRule.limit }) else { return "a limit must be 10 to 99.9, or 100 for the limit of the account itself" }
        return usual <= lastDay && lastDay <= lastHour ? nil : "a limit cannot be lower on the last day or in the last hour than before it"
    }

    /// "85%", or "85/95/100%" for its three steps.
    var text: String {
        let steps = [usual, lastDay, lastHour].map { String(QueueText.percent($0).dropLast()) }
        // The last hour is used up without being named, so that alone is not worth a word.
        return usual == lastDay && lastHour == LeaveRule.limit ? "\(steps[0])%" : "\(steps.joined(separator: "/"))%"
    }
}

/// When the user wants to hear about one account. It only tells, and has nothing to do with when the account is left.
public struct AccountReminder: Codable, Equatable, Sendable {
    /// Percentages of its week while it is in use, in rising order.
    let at: [Double]
    /// While it is not in use: 2 days, 1 day and 12 hours before its quota expires unused.
    let beforeReset: Bool

    init(at: [Double], beforeReset: Bool = false) {
        self.at = Set(at).sorted()
        self.beforeReset = beforeReset
    }

    /// Why this reminder is not possible, or nil.
    var wrong: String? {
        if at.isEmpty, !beforeReset { return "say when to remind: at one or more percentages, before the quota expires, or both" }
        return at.allSatisfy { (1...99.9).contains($0) } ? nil : "a reminder must be at 1 to 99.9 percent"
    }

    /// "at 80% and 90%, and before its quota expires"
    var text: String {
        let steps = at.map(QueueText.percent)
        let list = steps.count > 1 ? "at \(steps.dropLast().joined(separator: ", ")) and \(steps.last!)" : steps.first.map { "at \($0)" }
        return [list, beforeReset ? "before its quota expires" : nil].compactMap(\.self).joined(separator: ", and ")
    }
}

/// What the user has set for single accounts. It belongs to them and not to the queue, which can end.
struct AccountLimits: Codable, Equatable, Sendable {
    static let currentFormat = 1

    struct Entry: Codable, Equatable, Sendable {
        let account: AccountID
        /// What it was called when this was set, for a time without a queue.
        var name: String?
        /// For good.
        var always: AccountLimit?
        /// For one week, in place of `always`.
        var week: AccountLimit?
        /// Until its reset the queue does not offer it.
        var isSkipped = false
        /// nil: nothing is said about it.
        var reminder: AccountReminder?
        /// The weekly reset at which `week` and `isSkipped` end.
        var until: Date?

        /// A later reset than the one that was known means that the week is over, by an extra reset.
        func isThisWeek(_ reset: Date?, _ now: Date) -> Bool {
            guard let until, until > now else { return false }
            return reset.map { $0 <= until + Queue.sameReset } ?? true
        }

        /// Without what has ended. nil when nothing is left.
        func current(_ reset: Date?, _ now: Date) -> Entry? {
            var left = self
            if !isThisWeek(reset, now) { left.week = nil; left.isSkipped = false; left.until = nil }
            return left.always == nil && left.week == nil && !left.isSkipped && left.reminder == nil ? nil : left
        }
    }

    /// What the last change of the user has replaced.
    struct Last: Codable, Equatable, Sendable {
        /// A yes to taking this change back counts for no other one.
        let id: UUID
        let at: Date
        /// The command that did it.
        let command: String
        /// nil when there was no queue.
        let queue: Queue?
        let accounts: [Entry]
        /// The queue right after the change, or nil. When another one is there now, someone else has changed it.
        let edition: UUID?
        /// Its accounts.
        let after: [AccountID]
        /// The change was about whether the queue runs.
        let isState: Bool
    }

    var format = AccountLimits.currentFormat
    var accounts: [Entry] = []
    var last: Last?

    /// Also the queue from before the last change can be one that waited for answers. To go back to it is to pause.
    var switchingByItself: AccountLimits {
        var new = self
        new.last = last.map { last in
            let queue = last.queue?.switchingByItself
            return Last(id: last.id, at: last.at, command: last.command, queue: queue, accounts: last.accounts, edition: last.edition, after: last.after, isState: last.isState || queue?.state != last.queue?.state)
        }
        return new
    }

    var isPossible: Bool {
        accounts.allSatisfy { $0.reminder?.wrong == nil } && accounts.allSatisfy { entry in [entry.always, entry.week].allSatisfy { $0?.wrong == nil } && (entry.until != nil || entry.week == nil && !entry.isSkipped) }
            && last.map { AccountLimits(accounts: $0.accounts).isPossible && $0.queue?.isPossible != false } ?? true
    }
}

extension [AccountLimits.Entry] {
    func of(_ id: AccountID) -> AccountLimits.Entry? { first { $0.account == id } ?? first { $0.account.isSame(as: id) } }

    /// With `entry` in the place of the one for this account, or without it.
    func replacing(_ id: AccountID, with entry: AccountLimits.Entry?) -> Self {
        guard let old = of(id) else { return self + [entry].compactMap(\.self) }
        return compactMap { $0 == old ? entry : $0 }
    }

    /// Whether the user has set the same. The name can be another one by now, and cswap can report one reset some seconds apart.
    func isSame(as other: Self) -> Bool {
        count == other.count && zip(self, other).allSatisfy { one, two in
            one.account == two.account && one.always == two.always && one.week == two.week && one.isSkipped == two.isSkipped && one.reminder == two.reminder
                && abs((one.until ?? .distantPast).timeIntervalSince(two.until ?? .distantPast)) <= Queue.sameReset
        }
    }

    /// Without what has ended. cswap knows the resets, and when it was not read, a queue does that still looks.
    func current(_ accounts: [Account], _ queue: Queue?, _ now: Date) -> Self {
        let live = queue.flatMap { $0.state == .ended ? nil : $0 }
        return compactMap { $0.current(accounts.one($0.account)?.weeklyReset(now) ?? live?.reset(of: $0.account), now) }
    }

    /// Those that `text` can mean, of accounts that cswap does not list any more.
    func named(_ text: String) -> Self {
        let ways: [(Element) -> Bool] = [{ $0.account.stored == text }, { lostName($0) == text }, { $0.account.email == text }]
        return ways.lazy.map { filter($0) }.first { !$0.isEmpty } ?? []
    }

    /// What tells this account from the others here: its name from when the limit was set, or else what is stored.
    func lostName(_ entry: Element) -> String {
        let same = filter { $0.account.email == entry.account.email }
        guard same.count > 1 else { return entry.name ?? entry.account.email }
        guard let name = entry.name, name != entry.account.email, same.filter({ $0.name == name }).count == 1 else { return entry.account.stored }
        return name
    }

    /// The limit of this account now, or nil when it has none.
    func limit(of id: AccountID, reset: Date?, _ now: Date) -> AccountLimit? {
        of(id)?.current(reset, now).flatMap { $0.week ?? $0.always }
    }
    /// The limit of this account when its week has reached it.
    func reached(by account: Account?, _ now: Date) -> Double? {
        guard let account, let used = account.usage?.sevenDay?.pct else { return nil }
        let reset = account.weeklyReset(now)
        return limit(of: account.id, reset: reset, now)?.percent(reset: reset, now).orNil { used >= $0 }
    }
}

private extension Double {
    func orNil(_ holds: (Double) -> Bool) -> Double? { holds(self) ? self : nil }
}
