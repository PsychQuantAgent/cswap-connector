import Foundation

public struct SwitchAgentError: Error, Equatable, Sendable {
    public let message: String
}

/// Keeps one `switch-at` running outside any terminal or Claude session, as a per-user LaunchAgent.
///
/// The LaunchAgent file is the registration: launchd starts it again at the next
/// login while the file exists, and the run removes the file when it ends.
public struct SwitchAgent {
    public static let defaultLabel = "com.psychquantagent.cswap-connector.switch-at"
    /// Overrides the label, so a trial never touches the user's own registration.
    public static let labelVariable = "CSWAP_CONNECTOR_AGENT_LABEL"
    /// The variables that decide which accounts cswap sees.
    static let passedVariables = ["CLAUDE_CONFIG_DIR", "CLAUDE_SECURESTORAGE_CONFIG_DIR", "XDG_DATA_HOME"]
    static let launchctl = "/bin/launchctl"
    static let polls = 20

    let label: String
    let launchAgents: URL
    let dataRoot: URL
    let runner: CommandRunner
    let uid: uid_t
    let now: () -> Date
    let sleep: (TimeInterval) -> Void

    public init(
        label: String = SwitchAgent.defaultLabel,
        launchAgents: URL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/LaunchAgents"),
        dataRoot: URL,
        runner: CommandRunner = ProcessRunner(),
        uid: uid_t = getuid(),
        now: @escaping () -> Date = { Date() },
        sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) {
        self.label = label
        self.launchAgents = launchAgents
        self.dataRoot = dataRoot
        self.runner = runner
        self.uid = uid
        self.now = now
        self.sleep = sleep
    }

    var plistURL: URL { launchAgents.appendingPathComponent("\(label).plist") }
    var logURL: URL { dataRoot.appendingPathComponent("switch-at.log") }
    private var target: String { "gui/\(uid)/\(label)" }

    // MARK: - Commands

    /// Writes the LaunchAgent, starts it, and returns once launchd reports it running.
    /// `binary` must be a path that a plugin update keeps, so not one in the plugin cache.
    public func register(
        _ options: SwitchAtOptions, binary: String, cswap: String, environment: [String: String]
    ) -> Result<String, SwitchAgentError> {
        guard let until = options.until else { return fail("no end time") }
        let state = jobState()
        if let existing = registration(), state == .running || (existing.options?.until ?? .distantPast) > now() {
            return fail("one is already registered: \(existing.text); remove it with `switch-at --cancel`")
        }

        do {
            // What is left of one that has ended.
            try removeFileIfPresent()
            if state != .absent { bootOut() }
            try FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(at: launchAgents, withIntermediateDirectories: true)
            try Data().write(to: logURL)
            let plist = try PropertyListSerialization.data(
                fromPropertyList: definition(options, binary: binary, cswap: cswap, environment: environment), format: .xml, options: 0)
            // Fails if another registration got here first.
            try plist.write(to: plistURL, options: .withoutOverwriting)
            // launchd refuses a file that others can write to.
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plistURL.path)
        } catch {
            return fail("could not write the LaunchAgent: \(error.localizedDescription)")
        }

        let code = run(["bootstrap", "gui/\(uid)", plistURL.path])?.exitCode
        guard code == 0 else {
            finish()
            return fail("launchd did not accept the LaunchAgent (launchctl exit code \(code.map(String.init) ?? "none"))")
        }
        for _ in 0..<Self.polls {
            if jobState() == .running { return .success("registered: " + SwitchAt.announcement(options, until)) }
            if !hasFile { return .success("ended at once: \(lastLogLine() ?? "no output")") }
            sleep(0.5)
        }
        finish()
        return fail("launchd did not start the LaunchAgent")
    }

    public func status() -> String {
        guard let registration = registration() else {
            guard let line = lastLogLine() else { return "nothing is registered" }
            return "nothing is registered; the last one ended with:\n  \(line)"
        }
        let state: String
        switch jobState() {
        case .running: state = "registered and running"
        case .stopped: state = "registered, waiting for launchd to start it again"
        case .absent: state = "registered but not running, starts again at the next login"
        }
        let log = registration.log ?? logURL
        return "\(state): \(registration.text)\nlog: \(log.path)\nlast line: \(lastLogLine(of: log) ?? "none")"
    }

    public func cancel() -> Result<String, SwitchAgentError> {
        let registration = registration()
        guard registration != nil || jobState() != .absent else { return .success("nothing is registered") }
        do {
            try removeFileIfPresent()
        } catch {
            return fail("could not remove \(plistURL.path): \(error.localizedDescription)")
        }
        bootOut()
        guard jobState() == .absent else { return fail("launchd did not stop it; it will not start again at the next login") }
        return .success("cancelled: \(registration?.text ?? "a run without a LaunchAgent file")")
    }

    /// Ends the registration from inside the run itself. launchd then ends this
    /// process, so the outcome must be logged before.
    public func finish() {
        removeFile()
        bootOut()
    }

    // MARK: - LaunchAgent file

    private struct Registration {
        let options: SwitchAtOptions?
        let log: URL?

        var text: String {
            guard let options, let until = options.until else { return "a LaunchAgent file that cannot be read" }
            return "from \(options.from) to \(options.to) at \(AccountsBlock.formatPercent(options.at)), until \(SwitchAt.timestamp(until))"
        }
    }

    private func definition(
        _ options: SwitchAtOptions, binary: String, cswap: String, environment: [String: String]
    ) -> [String: Any] {
        var variables = environment.filter { Self.passedVariables.contains($0.key) }
        variables["PATH"] = "\(URL(fileURLWithPath: cswap).deletingLastPathComponent().path):/usr/bin:/bin:/usr/sbin:/sbin"
        variables["CLAUDE_PLUGIN_DATA"] = dataRoot.path
        variables[Self.labelVariable] = label
        return [
            "Label": label,
            "ProgramArguments": [binary, "switch-at"] + options.registeredArguments,
            "EnvironmentVariables": variables,
            "RunAtLoad": true,
            // Start again after a crash, not after a normal end.
            "KeepAlive": ["SuccessfulExit": false],
            "StandardOutPath": logURL.path,
            "StandardErrorPath": logURL.path,
        ]
    }

    private var hasFile: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    private func registration() -> Registration? {
        guard hasFile else { return nil }
        let plist = (try? Data(contentsOf: plistURL))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        let arguments = (plist?["ProgramArguments"] as? [String] ?? []).dropFirst(2)
        var options: SwitchAtOptions?
        if case .success(.resume(let found)) = SwitchAtCommand.parse(Array(arguments), now: now()) { options = found }
        return Registration(options: options, log: (plist?["StandardOutPath"] as? String).map(URL.init(fileURLWithPath:)))
    }

    private func removeFileIfPresent() throws {
        if hasFile { try FileManager.default.removeItem(at: plistURL) }
    }

    func removeFile() {
        try? removeFileIfPresent()
    }

    private func lastLogLine(of log: URL? = nil) -> String? {
        (try? String(contentsOf: log ?? logURL, encoding: .utf8))?.split(whereSeparator: \.isNewline).last.map(String.init)
    }

    // MARK: - launchd

    private enum JobState { case absent, stopped, running }

    private func jobState() -> JobState {
        guard let result = run(["print", target]), result.exitCode == 0 else { return .absent }
        // Nested sections have their own, deeper indented `state` lines.
        return String(decoding: result.stdout, as: UTF8.self).contains("\n\tstate = running\n") ? .running : .stopped
    }

    /// `bootout` can return before the job is gone, and a `bootstrap` in that window fails.
    private func bootOut() {
        _ = run(["bootout", target])
        for _ in 0..<Self.polls where jobState() != .absent { sleep(0.5) }
    }

    private func run(_ arguments: [String]) -> CommandResult? {
        try? runner.run(Self.launchctl, arguments, timeout: 30)
    }

    private func fail(_ message: String) -> Result<String, SwitchAgentError> {
        .failure(SwitchAgentError(message: message))
    }
}
