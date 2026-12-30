import Foundation

/// A rule for plans that the user stated, in their words. Only a note for the next proposal: nothing reads it to start or change a plan.
public struct RecordedRule: Codable, Equatable, Sendable {
    public let number: Int
    public let text: String
    /// The options of `switch-at` that carry it out, or empty when the program has none for it.
    public let options: [String]
    public let recordedAt: Date

    var line: String {
        "\(number). \(text) [" + (options.isEmpty ? "note only: the program cannot carry this out" : "carried out with: \(options.joined(separator: " "))")
            + ", recorded \(SwitchAt.timestamp(recordedAt))]"
    }
}

/// The user's rules, in the plugin's data directory on this Mac.
public struct RecordedRules: Sendable {
    private struct Contents: Codable {
        var last = 0
        var rules: [RecordedRule] = []
    }

    public static let usage = """
    usage: cswap-connector plan-rules --add <text> [--rules <name>] [--account <email>] [--at <pct or time>] [--after-reset keep|end]
           cswap-connector plan-rules --list
           cswap-connector plan-rules --remove <number>

    Keeps the user's rules for switch plans on this Mac, in plain words. The options after
    --add are those of `switch-at` that carry the rule out; without --account they hold
    for every account. Without any, the rule is a note, because the program cannot carry
    it out. A recorded rule never starts or changes a plan.
    Exit codes: 0 done, 2 wrong arguments, 9 the file could not be read or written.
    """

    let root: URL

    public init(root: URL) { self.root = root }

    var url: URL { root.appendingPathComponent("plan-rules.json") }

    public func run(_ arguments: [String], now: Date) -> SwitchAtOutcome {
        func wrong(_ message: String) -> SwitchAtOutcome { SwitchAtOutcome(exit: .badArguments, line: message) }
        switch (arguments.first, arguments.count) {
        case ("--help", 1), ("-h", 1):
            return SwitchAtOutcome(exit: .switched, line: Self.usage)
        case ("--list", 1):
            return change { $0.rules.isEmpty ? "no rules are recorded" : $0.rules.map(\.line).joined(separator: "\n") }
        case ("--remove", 2):
            guard let number = Int(arguments[1]) else { return wrong("--remove needs the number of a rule") }
            return change { contents in
                guard let index = contents.rules.firstIndex(where: { $0.number == number }) else { return nil }
                return "removed: \(contents.rules.remove(at: index).line)"
            } ?? wrong("there is no rule \(number)")
        case ("--add", 2...):
            let text = arguments[1].split(whereSeparator: \.isWhitespace).joined(separator: " ")
            guard !text.isEmpty, !text.hasPrefix("--") else { return wrong("--add needs the rule in words") }
            let options = Array(arguments.dropFirst(2))
            if let error = Self.check(options, now: now) { return wrong(error) }
            return change { contents in
                contents.last += 1
                contents.rules.append(RecordedRule(number: contents.last, text: text, options: options, recordedAt: now))
                return "recorded: \(contents.rules[contents.rules.count - 1].line)"
            }
        default:
            return wrong("use --add, --list or --remove; --help explains them")
        }
    }

    /// Uses the parser of `switch-at`, so a rule can only hold options that a plan understands.
    private static func check(_ options: [String], now: Date) -> String? {
        guard !options.isEmpty else { return nil }
        var values: [String: String] = [:]
        for index in stride(from: 0, to: options.count, by: 2) {
            guard ["--rules", "--account", "--at", "--after-reset"].contains(options[index]) else { return "unknown argument \(options[index])" }
            guard index + 1 < options.count else { return "\(options[index]) needs a value" }
            guard values.updateValue(options[index + 1], forKey: options[index]) == nil else { return "\(options[index]) is given twice" }
        }
        guard values.keys.contains(where: { $0 != "--account" }) else { return "--account alone is no rule; add --at or --after-reset" }
        let account = values["--account"] ?? "any"
        var plan = ["--account", account]
        for name in ["--at", "--after-reset"] { if let value = values[name] { plan += [name, value] } }
        if let rules = values["--rules"] { plan += ["--rules", rules] }
        if case .failure(let error) = SwitchAtCommand.parse(plan + ["--account", "\(account) 2", "--dry-run"], now: now) { return error.message }
        return nil
    }

    /// Reads, changes and writes the rules while no other process does. `body` returns nil when there is nothing to do.
    private func change(_ body: (inout Contents) -> String?) -> SwitchAtOutcome? {
        func failed(_ message: String) -> SwitchAtOutcome { SwitchAtOutcome(exit: .agentFailed, line: "the rules \(message)") }
        guard (try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)) != nil else { return failed("folder could not be created") }
        let result = withFileLock(root.appendingPathComponent("plan-rules.lock"), waiting: 5) { () -> SwitchAtOutcome? in
            let decoder = JSONDecoder(), encoder = JSONEncoder()
            decoder.dateDecodingStrategy = .iso8601
            encoder.dateEncodingStrategy = .iso8601
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            var contents = Contents()
            if FileManager.default.fileExists(atPath: url.path) {
                // Never replace rules that cannot be read with an empty list.
                guard let data = try? Data(contentsOf: url), let stored = try? decoder.decode(Contents.self, from: data) else { return failed("in \(url.path) could not be read") }
                contents = stored
            }
            let before = contents.rules
            guard let line = body(&contents) else { return nil }
            if contents.rules != before {
                guard let data = try? encoder.encode(contents), (try? data.write(to: url, options: .atomic)) != nil else { return failed("could not be stored") }
            }
            return SwitchAtOutcome(exit: .switched, line: line)
        }
        guard let result else { return failed("are in use by another process; try again") }
        return result
    }

    private func change(_ body: (inout Contents) -> String) -> SwitchAtOutcome {
        change { contents -> String? in body(&contents) } ?? SwitchAtOutcome(exit: .agentFailed, line: "nothing was changed")
    }
}
