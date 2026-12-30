import Foundation

/// The LaunchAgent that starts one short look after another, while a queue goes on without an answer.
/// No process of the plugin stays, and everything is in the queue file, so a crash or a restart needs nothing here.
public struct QueueAgent: Sendable {
    public static let defaultLabel = "com.psychquantagent.cswap-connector.queue"
    /// Overrides the label, so a trial never touches the user's own registration.
    public static let labelVariable = "CSWAP_CONNECTOR_AGENT_LABEL"
    /// The variables that decide which accounts cswap sees.
    static let passedVariables = ["CLAUDE_CONFIG_DIR", "CLAUDE_SECURESTORAGE_CONFIG_DIR", "XDG_DATA_HOME", labelVariable]
    static let launchctl = "/bin/launchctl"
    static let interval: TimeInterval = 120
    /// launchd starts no program more often.
    static let shortest: TimeInterval = 10

    let label: String
    let launchAgents: URL
    let dataRoot: URL
    let environment: [String: String]
    /// The running program, and cswap. nil when one of them cannot be found.
    let binary: String?, cswap: String?
    let runner: CommandRunner
    let uid: uid_t
    let sleep: @Sendable (TimeInterval) -> Void

    public init(dataRoot: URL, environment: [String: String], binary: String?, cswap: String?, launchAgents: URL? = nil,
                runner: CommandRunner = ProcessRunner(), uid: uid_t = getuid(), sleep: @escaping @Sendable (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }) {
        label = environment[Self.labelVariable].flatMap { $0.isEmpty ? nil : $0 + ".queue" } ?? Self.defaultLabel
        self.launchAgents = launchAgents ?? homeDirectory(environment).appendingPathComponent("Library/LaunchAgents")
        self.dataRoot = dataRoot
        self.environment = environment
        self.binary = binary
        self.cswap = cswap
        self.runner = runner
        self.uid = uid
        self.sleep = sleep
    }

    var plistURL: URL { launchAgents.appendingPathComponent("\(label).plist") }
    private var target: String { "gui/\(uid)/\(label)" }
    /// For this Claude config folder. All of them share one job, and that of another one is not touched here.
    var isRegistered: Bool { FileManager.default.fileExists(atPath: plistURL.path) && otherFolder == nil }

    /// Writes the LaunchAgent and hands it to launchd. Returns nil, or why it is not registered; then nothing is left.
    func register(every interval: TimeInterval = QueueAgent.interval) -> String? {
        guard let binary else { return "the path of this program is not known" }
        guard let cswap else { return ReaderFailure.cswapNotFound.message }
        if let other = otherFolder { return "a queue in \(other) already goes on without an answer, and only one can" }
        guard remove() else { return Self.notStopped }
        do {
            try FileManager.default.createDirectory(at: launchAgents, withIntermediateDirectories: true)
            try PropertyListSerialization.data(fromPropertyList: definition(binary, cswap, interval), format: .xml, options: 0).write(to: plistURL, options: .atomic)
            // launchd refuses a file that others can write to.
            try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plistURL.path)
        } catch {
            return "could not write the LaunchAgent: \(error.localizedDescription)"
        }
        let code = run(["bootstrap", "gui/\(uid)", plistURL.path])
        guard code == 0 else {
            _ = remove()
            return "launchd did not accept the LaunchAgent (launchctl exit code \(code.map(String.init) ?? "none"))"
        }
        return nil
    }

    static let notStopped = "launchd did not confirm that the background looks have stopped; try again"
    /// What `launchctl print` exits with when there is no such job.
    static let notFound: Int32 = 113

    /// Whether launchd confirmed that the job is gone. Without a file and a job there is nothing to do.
    func remove() -> Bool {
        guard otherFolder == nil else { return true }
        unlink(plistURL.path)
        guard let job = try? runner.run(Self.launchctl, ["print", target], timeout: 10) else { return false }
        guard job.exitCode != Self.notFound, !isOthers(String(decoding: job.stdout, as: UTF8.self)) else { return true }
        _ = run(["bootout", target])
        // `bootout` can return before the job is gone, and a `bootstrap` in that time fails.
        for _ in 0..<20 {
            if run(["print", target]) == Self.notFound { return true }
            sleep(0.5)
        }
        return false
    }

    /// From inside the job itself. launchd ends this process then, so everything else must be stored before.
    func removeSelf() {
        guard otherFolder == nil else { return }
        unlink(plistURL.path)
        _ = run(["bootout", target])
    }

    /// Puts the program of a newer version of the plugin into the LaunchAgent. Sessions that are still open with an
    /// older version leave it alone. Also brings back a LaunchAgent that is missing.
    func refresh(every interval: TimeInterval?) {
        guard let binary else { return }
        if isRegistered {
            guard let now = registered?.program, let (old, new) = Self.version(now).flatMap({ old in Self.version(binary).map { (old, $0) } }),
                  old.lexicographicallyPrecedes(new) else { return }
        }
        _ = register(every: interval ?? Self.interval)
    }

    /// From `…/versions/1.2.3/cswap-connector`.
    private static func version(_ path: String) -> [Int]? {
        let name = URL(fileURLWithPath: path).deletingLastPathComponent().lastPathComponent
        return ProgramVersions.isVersion(name) ? name.split(separator: ".").compactMap { Int($0) } : nil
    }

    // MARK: - LaunchAgent file

    private var registered: (program: String?, config: String?)? {
        guard let data = try? Data(contentsOf: plistURL), let plist = (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any] else { return nil }
        return ((plist["ProgramArguments"] as? [String])?.first, (plist["EnvironmentVariables"] as? [String: String])?["CLAUDE_CONFIG_DIR"])
    }

    /// The Claude config folder of a queue that goes on already, when it is another one than ours.
    private var otherFolder: String? {
        guard let registered else { return nil }
        return isOwn(registered.config) ? nil : registered.config ?? "the usual Claude config folder"
    }

    private func isOwn(_ config: String?) -> Bool {
        func folder(_ config: String?) -> URL {
            QueueStore(environment: environment.merging(["CLAUDE_CONFIG_DIR": config ?? ""]) { $1 }).folder.standardizedFileURL
        }
        return folder(config) == folder(environment["CLAUDE_CONFIG_DIR"])
    }

    /// Whether launchd has this job from another file or for another config folder, by what `launchctl print` says.
    private func isOthers(_ job: String) -> Bool {
        let lines = job.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
        func value(_ name: String) -> String? { lines.first { $0.hasPrefix(name) }.map { String($0.dropFirst(name.count)) } }
        guard let path = value("path = ") else { return false }
        return path != plistURL.path || !isOwn(value("CLAUDE_CONFIG_DIR => "))
    }

    private func definition(_ binary: String, _ cswap: String, _ interval: TimeInterval) -> [String: Any] {
        var variables = environment.filter { Self.passedVariables.contains($0.key) && !$0.value.isEmpty }
        variables["PATH"] = "\(URL(fileURLWithPath: cswap).deletingLastPathComponent().path):/usr/bin:/bin:/usr/sbin:/sbin"
        variables["CLAUDE_PLUGIN_DATA"] = dataRoot.path
        return [
            "Label": label,
            "ProgramArguments": [binary, "queue-step"],
            "EnvironmentVariables": variables,
            // No `ProcessType` `Background`: on a busy Mac it slows cswap down so much that every read times out.
            "StartInterval": Int(max(interval, Self.shortest).rounded()),
        ]
    }

    private func run(_ arguments: [String]) -> Int32? {
        (try? runner.run(Self.launchctl, arguments, timeout: 10))?.exitCode
    }
}
