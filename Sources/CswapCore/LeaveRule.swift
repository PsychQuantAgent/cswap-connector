import Foundation

/// When the account in use is left. A pure function of one reading, the logged limit errors and the time.
struct LeaveRule: Equatable, Sendable {
    /// From here on an account counts as full.
    static let full = 99.0
    /// Not the percentage that is shown, which is rounded: the limit itself, so that it stopped a request.
    static let limit = 100.0
    static let hour: TimeInterval = 3600

    /// From 40 to 99.9, or 100 for the limit itself.
    let percent: Double
    /// The user named this percentage for one switch, so it also holds in the last hour before the weekly reset.
    /// Otherwise the quota may be used up in that hour, because what is left then is lost.
    var exact = false
    /// For the 5-hour window, when `percent` is the account's own limit, which is about its week.
    var fiveHours: Double?

    /// Only an account below this is offered, or taken without an answer: from here on it is full, or would be left again at once.
    var takesBelow: Double { min(percent, Self.full) }
    var takesFiveHoursBelow: Double { min(fiveHours ?? percent, Self.full) }

    enum State: Equatable {
        case notMet
        /// Only the limit itself counts, and the account shows at least 99%, but no request was stopped yet.
        case limitNotReached
        case met(Reason)
    }

    enum Reason {
        case usage, limit

        /// The end of a sentence with "because".
        func text(_ name: String, used: String) -> String {
            self == .limit ? "\(name) had reached its limit" : "\(name) had used \(used)"
        }
    }

    func state(_ account: Account?, errors: LimitErrors?, _ now: Date) -> State {
        guard case .known = UsageReading(account, now: now), let account, let usage = account.usage else { return .notMet }
        var windows: [(path: KeyPath<Usage, UsageWindow?>, used: Double, needed: Double)] = []
        if let week = usage.sevenDay?.pct {
            let isLastHour = account.window(\.sevenDay, now).map { $0.reset <= now + Self.hour } ?? false
            windows.append((\.sevenDay, week, exact || !isLastHour ? percent : Self.limit))
        }
        // One that resets soon is full again soon, and a switch costs every open session its whole conversation.
        if let five = account.window(\.fiveHour, now), let used = five.used, five.reset > now + Self.hour { windows.append((\.fiveHour, used, fiveHours ?? percent)) }
        if windows.contains(where: { $0.needed < Self.limit && $0.used >= $0.needed }) { return .met(.usage) }
        let full = windows.filter { $0.needed >= Self.limit && $0.used >= Self.full }
        guard !full.isEmpty else { return .notMet }
        return full.contains { errors?.stopped(account, $0.path, now) == true } ? .met(.limit) : .limitNotReached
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
