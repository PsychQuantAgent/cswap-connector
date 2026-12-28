import Foundation

/// What the LaunchAgent runs: one switch, or a plan of several. There is one LaunchAgent, so never both.
enum AgentJob: Equatable, Sendable {
    /// `until` is set; `SwitchAgent.register` refuses one without it.
    case single(SwitchAtOptions)
    case plan(SwitchPlan)

    /// From the arguments in a LaunchAgent file.
    init?(registered arguments: [String], now: Date) {
        switch SwitchAtCommand.parse(arguments, now: now) {
        case .success(.resume(let options)): self = .single(options)
        case .success(.resumePlan(let plan)): self = .plan(plan)
        default: return nil
        }
    }

    var until: Date? {
        switch self {
        case .single(let options): return options.until
        case .plan(let plan): return plan.until
        }
    }

    var arguments: [String] {
        switch self {
        case .single(let options): return options.registeredArguments
        case .plan(let plan): return plan.registeredArguments
        }
    }

    var text: String {
        switch self {
        case .single(let options):
            return "from \(options.from) to \(options.to) at \(AccountsBlock.formatPercent(options.at)), until \(until.map(SwitchAt.timestamp) ?? "no end time")"
        case .plan(let plan):
            return plan.text
        }
    }

    var announcement: String {
        switch self {
        case .single(let options): return SwitchAt.announcement(options, options.until ?? .distantPast)
        case .plan(let plan): return plan.text
        }
    }
}

extension SwitchAtOptions {
    /// What the next session start tells Claude about a registered switch that ended.
    public func report(_ line: String, at date: Date) -> String {
        "\(EndReports.heading) the switch from \(from) to \(to) at \(AccountsBlock.formatPercent(at)) ended at \(SwitchAt.timestamp(date)): \(line)"
    }
}
