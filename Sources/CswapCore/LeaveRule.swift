import Foundation

/// When the account in use is left. A pure function of one reading, the logged limit errors and the time.
struct LeaveRule: Equatable, Sendable {
    /// From here on an account counts as full, and is never taken.
    static let full = 99.0
    /// Not the percentage that is shown, which is rounded: the limit itself, so that it stopped a request.
    static let limit = 100.0
    static let hour: TimeInterval = 3600

    /// From 40 to 99.9, or 100 for the limit itself.
    let percent: Double
    /// The user named this percentage for one switch, so it also holds in the last hour before the weekly reset.
    /// Otherwise the quota may be used up in that hour, because what is left then is lost.
    var exact = false

    enum State: Equatable {
        case notMet
        /// Only the limit itself counts, and the account shows at least 99%, but no request was stopped yet.
        case limitNotReached
        case met(Reason)
    }

    enum Reason {
        case usage, limit

        /// The end of a sentence with "because".
        func text(_ email: String, used: String) -> String {
            self == .limit ? "\(email) had reached its limit" : "\(email) had used \(used)"
        }
    }

    func state(_ account: Account?, errors: LimitErrors?, _ now: Date) -> State {
        guard case .known = UsageReading(account, now: now), let account, let usage = account.usage else { return .notMet }
        func reset(within time: TimeInterval, _ path: KeyPath<Usage, UsageWindow?>) -> Bool {
            account.window(path, now).map { $0.reset <= now + time } ?? false
        }
        var windows: [(used: Double, needed: Double)] = []
        if let week = usage.sevenDay?.pct {
            windows.append((week, exact || !reset(within: Self.hour, \.sevenDay) ? percent : Self.limit))
        }
        // It is full again soon, and a switch costs every open session its whole conversation.
        if let five = usage.fiveHour?.pct, !reset(within: Self.hour, \.fiveHour) { windows.append((five, percent)) }
        if windows.contains(where: { $0.needed < Self.limit && $0.used >= $0.needed }) { return .met(.usage) }
        guard windows.contains(where: { $0.needed >= Self.limit && $0.used >= Self.full }) else { return .notMet }
        return errors?.stopped(account, now) == true ? .met(.limit) : .limitNotReached
    }

    var text: String {
        percent < Self.limit ? AccountsBlock.formatPercent(percent) : "\(AccountsBlock.formatPercent(Self.limit)) (limit really reached)"
    }
}

extension Account {
    /// A window of a current reading that is not from before a reset.
    func window(_ path: KeyPath<Usage, UsageWindow?>, _ now: Date) -> (used: Double?, reset: Date)? {
        guard usageStatus == "ok", let window = usage?[keyPath: path],
              let reset = window.resetsAt.flatMap(AccountsBlock.parseDate), reset > now else { return nil }
        return (window.pct, reset)
    }
}
