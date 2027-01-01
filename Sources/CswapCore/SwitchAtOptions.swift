import Foundation

public struct SwitchAtArgumentError: Error, Equatable, Sendable {
    public let message: String
}

/// One agreed switch: which accounts, at what usage, and until when.
public struct SwitchAtOptions: Equatable, Sendable {
    /// The range cswap accepts for its own auto-switch threshold.
    private static let thresholds = 40.0...99.9
    /// 100 means that the limit was really reached, which is why nothing between 99.9 and 100 is accepted.
    static func accepts(_ percent: Double) -> Bool { thresholds.contains(percent) || percent == LeaveRule.limit }
    static let accepted = "a number from 40 to 99.9, or 100"
    static let intervals: ClosedRange<TimeInterval> = 1...3600

    /// As the user named them, and as they are shown once `accounts` is set.
    public let from: String
    public let to: String
    public let at: Double
    /// nil means the 7-day reset time of the `from` account.
    public let until: Date?
    /// nil: by the distance to `at` (`LookTimes`).
    public let interval: TimeInterval?
    public let dryRun: Bool
    /// Which accounts these are, once they were found in the list.
    var accounts: Accounts?

    struct Accounts: Equatable { let from: AccountID, to: AccountID }

    var fromID: AccountID { accounts?.from ?? AccountID(email: from) }
    var toID: AccountID { accounts?.to ?? AccountID(email: to) }

    var leave: LeaveRule { LeaveRule(percent: at, exact: true) }

    /// The same with the accounts that `from` and `to` name. `shown` are the names that the user knows from the queue.
    func resolved(in list: [Account], shown: AccountNames? = nil) -> Result<SwitchAtOptions, SwitchAtArgumentError> {
        let names = AccountNames(list)
        return names.find(from, as: "--from", shown: shown).flatMap { from in
            names.find(to, as: "--to", shown: shown).flatMap { to in
                guard from != to else { return .failure(SwitchAtArgumentError(message: "--from and --to are the same account")) }
                return .success(SwitchAtOptions(from: names.name(from), to: names.name(to), at: at, until: until, interval: interval, dryRun: dryRun,
                                                accounts: Accounts(from: from, to: to)))
            }
        }
    }

    func with(until: Date? = nil, interval: TimeInterval? = nil) -> SwitchAtOptions {
        SwitchAtOptions(from: from, to: to, at: at, until: until ?? self.until, interval: interval ?? self.interval, dryRun: dryRun, accounts: accounts)
    }
}

/// The command line of `switch-at`.
public enum SwitchAtCommand: Equatable, Sendable {
    case help
    case watch(SwitchAtOptions)
    case register(SwitchAtOptions)
    case status
    case cancel

    static let timeFormat = "an ISO 8601 time with an offset, such as 2026-01-31T14:00:00+08:00"

    public static func parse(_ arguments: [String], now: Date) -> Result<SwitchAtCommand, SwitchAtArgumentError> {
        func fail(_ message: String) -> Result<SwitchAtCommand, SwitchAtArgumentError> {
            .failure(SwitchAtArgumentError(message: message))
        }

        for (name, command) in [("--help", SwitchAtCommand.help), ("-h", .help), ("--status", .status), ("--cancel", .cancel)]
        where arguments.contains(name) {
            return arguments == [name] ? .success(command) : fail("\(name) takes no other arguments")
        }
        if let replacement = replacement(for: arguments) { return fail(replacement) }

        var values: [String: String] = [:]
        var flags: Set<String> = []
        var rest = arguments[...]
        while let name = rest.popFirst() {
            switch name {
            case "--dry-run", "--background":
                guard flags.insert(name).inserted else { return fail("\(name) is given twice") }
            case "--from", "--to", "--at", "--until", "--interval":
                guard let value = rest.popFirst(), !value.hasPrefix("--") else { return fail("\(name) needs a value") }
                guard values.updateValue(value, forKey: name) == nil else { return fail("\(name) is given twice") }
            default:
                return fail("unknown argument \(name)")
            }
        }
        if flags.count > 1 { return fail("\(flags.sorted().joined(separator: " and ")) cannot be combined") }

        guard let from = values["--from"] else { return fail("--from is required") }
        guard let to = values["--to"] else { return fail("--to is required") }
        guard let atText = values["--at"] else { return fail("--at is required") }
        guard from != to else { return fail("--from and --to are the same account") }
        guard let at = Double(atText), SwitchAtOptions.accepts(at) else {
            let time = AccountsBlock.parseDate(atText) == nil ? "" : "; a time is no longer possible, so tell the user, or use `queue switch \(shellWord(to))` when the time has come"
            return fail("--at must be \(SwitchAtOptions.accepted)\(time)")
        }
        let interval = values["--interval"].map { Double($0) ?? .nan }
        guard interval.map(SwitchAtOptions.intervals.contains) ?? true else {
            return fail("--interval must be a number of seconds from 1 to 3600")
        }
        var until: Date?
        if let text = values["--until"] {
            until = AccountsBlock.parseDate(text)
            guard let until else { return fail("--until must be \(timeFormat)") }
            guard until > now else { return fail("--until is in the past") }
        }
        let options = SwitchAtOptions(from: from, to: to, at: at, until: until, interval: interval, dryRun: flags.contains("--dry-run"))
        return .success(flags.contains("--background") ? .register(options) : .watch(options))
    }

    /// 0.7.0 was the last version with plans. The answer names the `queue` command for the same accounts.
    private static func replacement(for arguments: [String]) -> String? {
        guard let old = arguments.first(where: { ["--account", "--rules", "--after-reset", "--replace"].contains($0) }) else { return nil }
        let accounts = zip(arguments, arguments.dropFirst()).filter { $0.0 == "--account" && !$0.1.hasPrefix("--") }.map(\.1)
        return "\(old) was removed, because a plan is now a queue that goes round once; "
            + "use `queue set \(accounts.isEmpty ? "<account> <account>" : accounts.map(shellWord).joined(separator: " ")) --once`, and see `queue --help`"
    }
}
