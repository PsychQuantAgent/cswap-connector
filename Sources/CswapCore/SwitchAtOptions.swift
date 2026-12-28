import Foundation

public struct SwitchAtArgumentError: Error, Equatable, Sendable {
    public let message: String
}

/// One agreed switch: which accounts, at what usage, and until when.
public struct SwitchAtOptions: Equatable, Sendable {
    /// The range cswap accepts for its own auto-switch threshold.
    private static let thresholds = 40.0...99.9
    /// 100 means that the limit was really reached, which is why nothing between 99.9 and 100 is accepted.
    static func accepts(_ percent: Double) -> Bool { thresholds.contains(percent) || percent == LeaveCondition.lastHourLimit }
    static let accepted = "a number from 40 to 99.9, or 100"
    static let intervals: ClosedRange<TimeInterval> = 1...3600

    public let from: String
    public let to: String
    public let at: Double
    /// nil means the 7-day reset time of the `from` account.
    public let until: Date?
    public let interval: TimeInterval
    public let dryRun: Bool

    /// When `from` is left, by the same rules as in a plan.
    var leave: LeaveCondition { .usage(at) }

    /// Checks that `from` and `to` each name one account.
    func check(against accounts: [Account]) -> SwitchAtArgumentError? {
        Self.check("--from", from, in: accounts) ?? Self.check("--to", to, in: accounts)
    }

    static func check(_ name: String, _ email: String, in accounts: [Account]) -> SwitchAtArgumentError? {
        switch accounts.filter({ $0.email == email }).count {
        case 1: return nil
        case 0: return SwitchAtArgumentError(message: "\(name) \(email) is not in `cswap list`")
        default: return SwitchAtArgumentError(message: "\(name) \(email) matches more than one account in `cswap list`")
        }
    }

    /// The command line that launchd runs. `until` must be set: a later start must not compute a new one.
    var registeredArguments: [String] {
        ["--from", from, "--to", to, "--at", String(at), "--until", until.map(SwitchAt.timestamp) ?? "",
         "--interval", String(interval), "--registered"]
    }

    func with(until: Date) -> SwitchAtOptions {
        SwitchAtOptions(from: from, to: to, at: at, until: until, interval: interval, dryRun: dryRun)
    }
}

/// The command line of `switch-at`.
public enum SwitchAtCommand: Equatable, Sendable {
    case help
    case watch(SwitchAtOptions)
    case register(SwitchAtOptions)
    /// Started by launchd from a LaunchAgent that `register` wrote.
    case resume(SwitchAtOptions)
    /// A dry run; without `until`, the account list decides it.
    case previewPlan(steps: [SwitchPlan.Step], until: Date?, interval: TimeInterval, replace: Bool = false)
    case registerPlan(SwitchPlan, replace: Bool = false)
    /// Started by launchd, like `resume`.
    case resumePlan(SwitchPlan)
    case status
    case cancel

    public static func parse(_ arguments: [String], now: Date) -> Result<SwitchAtCommand, SwitchAtArgumentError> {
        func fail(_ message: String) -> Result<SwitchAtCommand, SwitchAtArgumentError> {
            .failure(SwitchAtArgumentError(message: message))
        }

        for (name, command) in [("--help", SwitchAtCommand.help), ("-h", .help), ("--status", .status), ("--cancel", .cancel)]
        where arguments.contains(name) {
            return arguments == [name] ? .success(command) : fail("\(name) takes no other arguments")
        }

        var values: [String: String] = [:]
        var flags: Set<String> = []
        var replace = false
        // The accounts of a plan, each with the `--at` that follows it.
        var accounts: [PlanAccount] = []
        var rest = arguments[...]
        while let name = rest.popFirst() {
            switch name {
            case "--dry-run", "--background", "--registered":
                flags.insert(name)
            case "--replace":
                replace = true
            case "--account", "--from", "--to", "--at", "--until", "--interval", "--rules", "--after-reset":
                guard let value = rest.popFirst(), !value.hasPrefix("--") else { return fail("\(name) needs a value") }
                if name == "--account" {
                    guard !accounts.contains(where: { $0.email == value }) else { return fail("--account \(value) is given twice") }
                    accounts.append(PlanAccount(email: value))
                } else if name == "--at", let last = accounts.last {
                    guard last.at == nil else { return fail("--at is given twice for \(last.email)") }
                    accounts[accounts.count - 1].at = value
                } else if name == "--after-reset" {
                    guard let last = accounts.last else { return fail("--after-reset must follow the --account it belongs to") }
                    guard last.afterReset == nil else { return fail("--after-reset is given twice for \(last.email)") }
                    guard let choice = AfterReset(rawValue: value) else { return fail("--after-reset must be keep or end") }
                    accounts[accounts.count - 1].afterReset = choice
                } else if values.updateValue(value, forKey: name) != nil {
                    return fail("\(name) is given twice")
                }
            default:
                return fail("unknown argument \(name)")
            }
        }
        if flags.count > 1 { return fail("\(flags.sorted().joined(separator: " and ")) cannot be combined") }
        if !accounts.isEmpty { return parsePlan(accounts, values, flags, replace: replace, now: now) }
        if replace || values["--rules"] != nil { return fail("\(replace ? "--replace" : "--rules") is only for a plan") }

        guard let from = values["--from"] else { return fail("--from is required") }
        guard let to = values["--to"] else { return fail("--to is required") }
        guard let atText = values["--at"] else { return fail("--at is required") }
        guard from != to else { return fail("--from and --to are the same account") }
        guard let at = Double(atText), SwitchAtOptions.accepts(at) else {
            return fail("--at must be \(SwitchAtOptions.accepted)")
        }
        let registered = flags.contains("--registered")
        return parseTimes(values, registered: registered, now: now).flatMap { until, interval in
            if registered, until == nil { return fail("--registered needs --until") }
            let options = SwitchAtOptions(
                from: from, to: to, at: at, until: until, interval: interval, dryRun: flags.contains("--dry-run"))
            if registered { return .success(.resume(options)) }
            return .success(flags.contains("--background") ? .register(options) : .watch(options))
        }
    }

    private static func parseTimes(
        _ values: [String: String], registered: Bool, now: Date
    ) -> Result<(until: Date?, interval: TimeInterval), SwitchAtArgumentError> {
        guard let interval = Double(values["--interval"] ?? "60"), SwitchAtOptions.intervals.contains(interval) else {
            return .failure(SwitchAtArgumentError(message: "--interval must be a number of seconds from 1 to 3600"))
        }
        guard let text = values["--until"] else { return .success((nil, interval)) }
        guard let until = AccountsBlock.parseDate(text) else {
            return .failure(SwitchAtArgumentError(message: "--until must be \(timeFormat)"))
        }
        // launchd may start a registered run after its end time; that run must end normally.
        guard registered || until > now else { return .failure(SwitchAtArgumentError(message: "--until is in the past")) }
        return .success((until, interval))
    }

    private static let timeFormat = "an ISO 8601 time with an offset, such as 2026-01-31T14:00:00+08:00"

    private struct PlanAccount {
        let email: String
        var at: String?
        var afterReset: AfterReset?
    }

    private static func parsePlan(
        _ accounts: [PlanAccount], _ values: [String: String], _ flags: Set<String>, replace: Bool, now: Date
    ) -> Result<SwitchAtCommand, SwitchAtArgumentError> {
        func fail(_ message: String) -> Result<SwitchAtCommand, SwitchAtArgumentError> {
            .failure(SwitchAtArgumentError(message: message))
        }
        if values["--from"] != nil || values["--to"] != nil { return fail("--account cannot be combined with --from or --to") }
        if values["--at"] != nil { return fail("in a plan, --at must follow the --account it belongs to") }
        guard accounts.count > 1 else { return fail("a plan needs two or more --account") }
        guard let rules = PlanRules(rawValue: values["--rules"] ?? PlanRules.expiringFirst.rawValue) else {
            return fail("--rules must be \(PlanRules.allCases.map(\.rawValue).joined(separator: " or "))")
        }

        let registered = flags.contains("--registered")
        var steps: [SwitchPlan.Step] = []
        for account in accounts {
            let (email, at) = (account.email, account.at)
            let leave: LeaveCondition
            if at == nil {
                leave = rules.leave
            } else if let percent = at.flatMap(Double.init), SwitchAtOptions.accepts(percent) {
                leave = .usage(percent)
            } else if let time = at.flatMap(AccountsBlock.parseDate) {
                guard registered || time > now else { return fail("the leave time of \(email) is in the past") }
                leave = .time(time)
            } else {
                return fail("--at must be \(SwitchAtOptions.accepted), or in a plan \(timeFormat)")
            }
            steps.append(SwitchPlan.Step(email: email, leave: leave, afterReset: account.afterReset))
        }
        return parseTimes(values, registered: registered, now: now).flatMap { until, interval in
            if flags.contains("--dry-run") { return .success(.previewPlan(steps: steps, until: until, interval: interval, replace: replace)) }
            guard registered || flags.contains("--background") else { return fail("a plan needs --background or --dry-run") }
            // The user agreed to a deadline that was shown; a default computed now could be another one.
            guard let until else {
                return fail(registered ? "--registered needs --until" : "a plan needs --until with --background; --dry-run shows the default")
            }
            let plan = SwitchPlan(steps: steps, until: until, interval: interval)
            if let error = plan.lateLeaveTime { return .failure(error) }
            return .success(registered ? .resumePlan(plan) : .registerPlan(plan, replace: replace))
        }
    }
}
