import Foundation

/// A switch or plan that 0.7.0 or older registered. It runs to its end with the program of its own version,
/// and only that program knows its files. So this version asks it, and changes nothing by itself.
public struct OldRegistration: Sendable {
    public static let defaultLabel = "com.psychquantagent.cswap-connector.switch-at"

    let plistURL: URL
    let label: String
    let dataRoot: URL
    let runner: CommandRunner
    let launchctl: Launchctl
    let uid: uid_t

    public init(dataRoot: URL, environment: [String: String], launchAgents: URL? = nil, runner: CommandRunner = ProcessRunner(),
                uid: uid_t = getuid(), sleep: @escaping @Sendable (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        label = Self.label(environment)
        plistURL = (launchAgents ?? homeDirectory(environment).appendingPathComponent("Library/LaunchAgents")).appendingPathComponent("\(label).plist")
        self.dataRoot = dataRoot
        self.runner = runner
        launchctl = Launchctl(runner: runner, sleep: sleep)
        self.uid = uid
    }

    /// The reports of how something ended are still stored under this name.
    public static func label(_ environment: [String: String]) -> String {
        environment[QueueAgent.labelVariable].flatMap { $0.isEmpty ? nil : $0 } ?? defaultLabel
    }

    private enum State { case none, registered, onlyJob, unknown }

    /// The old program removes its file first when its switch or plan ends, so launchd can still have the job without it.
    private var state: State {
        if FileManager.default.fileExists(atPath: plistURL.path) { return .registered }
        return launchctl.has(target).map { $0 ? .onlyJob : .none } ?? .unknown
    }

    private var target: String { "gui/\(uid)/\(label)" }

    private static let unreadable = "an older version registered a switch, but its registration cannot be read"
    private static let unknown = "launchd does not say whether a switch that an older version registered is still there; try again"

    /// Why nothing can be set or registered beside it, or nil.
    func refusal() -> String? {
        switch state {
        case .none: nil
        case .registered, .onlyJob: "a switch or plan that an older version registered has not ended; see `switch-at --status`, or end it with `switch-at --cancel`"
        case .unknown: Self.unknown
        }
    }

    /// nil when there is none.
    func status() -> String? {
        let state = state
        switch state {
        case .none: return nil
        case .unknown: return Self.unknown
        case .registered, .onlyJob: return (state == .registered ? ask("--status")?.text : nil) ?? "\(Self.unreadable); `switch-at --cancel` removes it"
        }
    }

    func cancel() -> SwitchAtOutcome? {
        func failed(_ why: String) -> SwitchAtOutcome { SwitchAtOutcome(exit: .agentFailed, line: why) }
        switch state {
        case .none: return nil
        case .unknown: return failed(Self.unknown)
        case .onlyJob: break
        case .registered:
            if let answer = ask("--cancel") { return SwitchAtOutcome(exit: answer.code == 0 ? .switched : .agentFailed, line: answer.text) }
        }
        // The file goes last: until then, it is what shows that something is left.
        guard launchctl.end(target) else { return failed(QueueAgent.notStopped) }
        guard unlink(plistURL.path) == 0 || errno == ENOENT else { return failed("\(plistURL.path) cannot be removed") }
        return SwitchAtOutcome(exit: .switched, line: "cancelled: \(Self.unreadable)")
    }

    /// Runs the program that the LaunchAgent names, but only one that the wrapper installed.
    private func ask(_ option: String) -> (code: Int32, text: String)? {
        guard let data = try? Data(contentsOf: plistURL), let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any],
              let program = (plist["ProgramArguments"] as? [String])?.first, let real = realpath(program, nil), let own = realpath(dataRoot.path, nil) else { return nil }
        defer { free(real); free(own) }
        guard String(cString: real).hasPrefix(String(cString: own) + "/"),
              let result = try? runner.run(program, ["switch-at", option], timeout: 90) else { return nil }
        let text = String(decoding: result.stdout, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return (result.exitCode, text.isEmpty ? "the program of the older version gave no answer (exit code \(result.exitCode))" : text)
    }
}
