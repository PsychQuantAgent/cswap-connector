import Foundation

public struct SwitchAtArgumentError: Error, Equatable, Sendable {
    public let message: String
}

/// One agreed switch: which accounts, at what usage, and until when.
public struct SwitchAtOptions: Equatable, Sendable {
    /// The range cswap accepts for its own auto-switch threshold.
    static let thresholds = 40.0...99.9
    static let intervals: ClosedRange<TimeInterval> = 1...3600

    public let from: String
    public let to: String
    public let at: Double
    /// nil means the 7-day reset time of the `from` account.
    public let until: Date?
    public let interval: TimeInterval
    public let dryRun: Bool

    /// Checks that `from` and `to` each name one account.
    func check(against accounts: [Account]) -> SwitchAtArgumentError? {
        for (name, email) in [("--from", from), ("--to", to)] {
            switch accounts.filter({ $0.email == email }).count {
            case 1: continue
            case 0: return SwitchAtArgumentError(message: "\(name) \(email) is not in `cswap list`")
            default: return SwitchAtArgumentError(message: "\(name) \(email) matches more than one account in `cswap list`")
            }
        }
        return nil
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
        var rest = arguments[...]
        while let name = rest.popFirst() {
            switch name {
            case "--dry-run", "--background", "--registered":
                flags.insert(name)
            case "--from", "--to", "--at", "--until", "--interval":
                guard let value = rest.first, !value.hasPrefix("--") else { return fail("\(name) needs a value") }
                guard values.updateValue(value, forKey: name) == nil else { return fail("\(name) is given twice") }
                rest.removeFirst()
            default:
                return fail("unknown argument \(name)")
            }
        }
        if flags.count > 1 { return fail("\(flags.sorted().joined(separator: " and ")) cannot be combined") }

        guard let from = values["--from"] else { return fail("--from is required") }
        guard let to = values["--to"] else { return fail("--to is required") }
        guard let atText = values["--at"] else { return fail("--at is required") }
        guard from != to else { return fail("--from and --to are the same account") }
        guard let at = Double(atText), SwitchAtOptions.thresholds.contains(at) else {
            return fail("--at must be a number from 40 to 99.9")
        }
        guard let interval = Double(values["--interval"] ?? "60"), SwitchAtOptions.intervals.contains(interval) else {
            return fail("--interval must be a number of seconds from 1 to 3600")
        }
        let registered = flags.contains("--registered")
        var until: Date?
        if let text = values["--until"] {
            guard let date = AccountsBlock.parseDate(text) else {
                return fail("--until must be an ISO 8601 time with an offset, such as 2026-01-31T14:00:00+08:00")
            }
            // launchd may start a registered run after its end time; that run must end normally.
            guard registered || date > now else { return fail("--until is in the past") }
            until = date
        }
        if registered, until == nil { return fail("--registered needs --until") }

        let options = SwitchAtOptions(
            from: from, to: to, at: at, until: until, interval: interval, dryRun: flags.contains("--dry-run"))
        if registered { return .success(.resume(options)) }
        return .success(flags.contains("--background") ? .register(options) : .watch(options))
    }
}
