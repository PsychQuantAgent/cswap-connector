import Foundation

/// When a plan leaves an account.
public enum LeaveCondition: Codable, Equatable, Sendable {
    /// Nothing was given: at 99%. In the last hour before the account's 7-day reset at 100%,
    /// because what is left then would be lost.
    case standard
    /// At exactly this usage, also in the last hour.
    case usage(Double)
    /// At this time, or earlier when the standard condition is met: staying on a full account would block the user.
    case time(Date)

    static let standardLimit = 99.0
    static let lastHourLimit = 100.0
    static let lastHour: TimeInterval = 3600

    /// The usage from which an unused account counts as full, also in its last hour.
    var fullFrom: Double {
        if case .usage(let percent) = self { return percent }
        return Self.standardLimit
    }

    /// The usage at which the account in use is left. `weeklyReset` is nil when cswap gives none.
    func limit(weeklyReset: Date?, now: Date) -> Double {
        if case .usage(let percent) = self { return percent }
        guard let left = weeklyReset?.timeIntervalSince(now), left > 0, left <= Self.lastHour else { return Self.standardLimit }
        return Self.lastHourLimit
    }

    var time: Date? {
        if case .time(let date) = self { return date }
        return nil
    }

    /// The value of `--at`, or nil when nothing was given.
    var argument: String? {
        switch self {
        case .standard: return nil
        case .usage(let percent): return String(percent)
        case .time(let date): return SwitchAt.timestamp(date)
        }
    }

    var text: String {
        let standard = "\(AccountsBlock.formatPercent(Self.standardLimit)) (\(AccountsBlock.formatPercent(Self.lastHourLimit)) in the last hour before its 7-day reset)"
        switch self {
        case .standard: return standard
        case .usage(let percent): return AccountsBlock.formatPercent(percent)
        case .time(let date): return "\(SwitchAt.timestamp(date)), or earlier at \(standard)"
        }
    }
}

/// Several switches the user agreed to at once: which accounts in which order, when to leave each, and until when.
public struct SwitchPlan: Codable, Equatable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public let email: String
        public let leave: LeaveCondition
    }

    /// Two or more different accounts; the first is the active one at registration.
    public let steps: [Step]
    public let until: Date
    public let interval: TimeInterval

    /// The command line that launchd runs.
    var registeredArguments: [String] {
        steps.flatMap { ["--account", $0.email] + ($0.leave.argument.map { ["--at", $0] } ?? []) }
            + ["--until", SwitchAt.timestamp(until), "--interval", String(interval), "--registered"]
    }

    var text: String {
        "a plan of \(steps.count) accounts (\(steps.map(\.email).joined(separator: ", "))), until \(SwitchAt.timestamp(until))"
    }

    func leave(_ email: String) -> LeaveCondition {
        steps.first { $0.email == email }?.leave ?? .standard
    }

    /// Each leave time must come before the end of the plan; otherwise it could never apply.
    var lateLeaveTime: SwitchAtArgumentError? {
        steps.first { ($0.leave.time ?? .distantPast) >= until }
            .map { SwitchAtArgumentError(message: "the leave time of \($0.email) is not before --until") }
    }
}
