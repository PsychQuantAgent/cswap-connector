import Foundation

/// The named rules for the accounts of a plan that have no condition of their own.
public enum PlanRules: String, CaseIterable, Codable, Sendable {
    case expiringFirst = "use-what-expires-first"
    case everything = "use-everything-up"

    var leave: LeaveCondition { self == .everything ? .useUp : .standard }
    var text: String { rawValue.replacingOccurrences(of: "-", with: " ") }
}

/// What happens to an account that resets before its turn.
public enum AfterReset: String, CaseIterable, Codable, Sendable {
    case keep
    case end

    var text: String { self == .keep ? "keeps its place" : "moves to the end" }
}

/// When a plan leaves an account. 100% means that the limit was really reached, so that it stopped a request,
/// and not the percentage that is shown: see `PlanDecision.state`.
public enum LeaveCondition: Codable, Equatable, Sendable {
    /// Nothing was given: at 99%. In the last hour before the account's 7-day reset at 100%,
    /// because what is left then would be lost. At the latest at that reset, so that the next
    /// account is used before its own quota expires.
    case standard
    /// At 100% at any time, and at the latest at the account's 7-day reset.
    case useUp
    /// At exactly this usage, also in the last hour and over a reset.
    case usage(Double)
    /// At this time, or earlier at the usage of the standard condition: staying on a full account would block the user.
    case time(Date)

    static let standardLimit = 99.0
    static let lastHourLimit = 100.0
    static let lastHour: TimeInterval = 3600

    /// The usage from which an account that is to be taken counts as full, also in its last hour. Never above 99%:
    /// it would have to be left again almost at once.
    var fullFrom: Double {
        if case .usage(let percent) = self { return min(percent, Self.standardLimit) }
        return Self.standardLimit
    }

    /// The usage at which the account in use is left. `weeklyReset` is nil when cswap gives none.
    func limit(weeklyReset: Date?, now: Date) -> Double {
        if case .usage(let percent) = self { return percent }
        if self == .useUp { return Self.lastHourLimit }
        guard let left = weeklyReset?.timeIntervalSince(now), left > 0, left <= Self.lastHour else { return Self.standardLimit }
        return Self.lastHourLimit
    }

    var leavesAtReset: Bool { self == .standard || self == .useUp }

    var time: Date? {
        if case .time(let date) = self { return date }
        return nil
    }

    /// The value of `--at`, or nil when nothing was given.
    var argument: String? {
        switch self {
        case .standard, .useUp: return nil
        case .usage(let percent): return String(percent)
        case .time(let date): return SwitchAt.timestamp(date)
        }
    }

    var text: String { text(reset: nil) }

    /// With the reset time, when it is known.
    func text(reset: Date?) -> String {
        let atReset = ", at the latest at \(reset.map { "its 7-day reset \(SwitchAt.timestamp($0))" } ?? "that reset")"
        let limit = "\(AccountsBlock.formatPercent(Self.lastHourLimit)) (limit really reached)"
        let standard = "\(AccountsBlock.formatPercent(Self.standardLimit)), or \(limit) in the last hour before its 7-day reset"
        switch self {
        case .standard: return standard + atReset
        case .useUp:
            return limit + (reset == nil ? ", at the latest at its 7-day reset" : atReset)
        case .usage(let percent): return percent < Self.lastHourLimit ? AccountsBlock.formatPercent(percent) : limit
        case .time(let date): return "\(SwitchAt.timestamp(date)), or earlier at \(standard)"
        }
    }
}

/// Several switches the user agreed to at once: which accounts in which order, when to leave each, and until when.
public struct SwitchPlan: Codable, Equatable, Sendable {
    public struct Step: Codable, Equatable, Sendable {
        public let email: String
        public let leave: LeaveCondition
        /// nil: the user did not choose. The account then keeps its place, and a reset raises a question.
        public var afterReset: AfterReset?

        public init(email: String, leave: LeaveCondition, afterReset: AfterReset? = nil) {
            self.email = email
            self.leave = leave
            self.afterReset = afterReset
        }
    }

    /// Two or more different accounts; the first is the active one at registration.
    public let steps: [Step]
    public let until: Date
    public let interval: TimeInterval

    /// The command line that launchd runs.
    var registeredArguments: [String] {
        ["--rules", rules.rawValue] + steps.flatMap(\.arguments)
            + ["--until", SwitchAt.timestamp(until), "--interval", String(interval), "--registered"]
    }

    /// The rules of the accounts without a condition of their own.
    var rules: PlanRules { steps.contains { $0.leave == .useUp } ? .everything : .expiringFirst }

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

extension SwitchPlan.Step {
    var arguments: [String] {
        ["--account", email] + (leave.argument.map { ["--at", $0] } ?? []) + (afterReset.map { ["--after-reset", $0.rawValue] } ?? [])
    }
}
