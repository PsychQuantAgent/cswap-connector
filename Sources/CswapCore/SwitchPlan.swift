import Foundation

/// When a plan leaves an account: at a usage or at a time, never both.
public enum LeaveCondition: Codable, Equatable, Sendable {
    case usage(Double)
    case time(Date)

    static let defaultLimit = 99.0

    /// The usage from which the account counts as full when the plan looks for the next one.
    var limit: Double {
        if case .usage(let percent) = self { return percent }
        return Self.defaultLimit
    }

    var time: Date? {
        if case .time(let date) = self { return date }
        return nil
    }

    var argument: String {
        switch self {
        case .usage(let percent): return String(percent)
        case .time(let date): return SwitchAt.timestamp(date)
        }
    }

    var text: String {
        switch self {
        case .usage(let percent): return AccountsBlock.formatPercent(percent)
        case .time(let date): return SwitchAt.timestamp(date)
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
        steps.flatMap { ["--account", $0.email, "--at", $0.leave.argument] }
            + ["--until", SwitchAt.timestamp(until), "--interval", String(interval), "--registered"]
    }

    var text: String {
        "a plan of \(steps.count) accounts (\(steps.map(\.email).joined(separator: ", "))), until \(SwitchAt.timestamp(until))"
    }

    func leave(_ email: String) -> LeaveCondition {
        steps.first { $0.email == email }?.leave ?? .usage(LeaveCondition.defaultLimit)
    }

    /// Each leave time must come before the end of the plan; otherwise it could never apply.
    var lateLeaveTime: SwitchAtArgumentError? {
        steps.first { ($0.leave.time ?? .distantPast) >= until }
            .map { SwitchAtArgumentError(message: "the leave time of \($0.email) is not before --until") }
    }
}
