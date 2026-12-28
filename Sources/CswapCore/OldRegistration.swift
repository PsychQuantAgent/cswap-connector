import Foundation

/// A switch or plan that 0.7.0 or older registered. It runs to its end with the program of its own version,
/// and only that program knows its files. So this version asks it, and changes nothing by itself.
public struct OldRegistration: Sendable {
    public static let defaultLabel = "com.psychquantagent.cswap-connector.switch-at"

    let plistURL: URL
    let label: String
    let dataRoot: URL
    let runner: CommandRunner
    let uid: uid_t

    public init(dataRoot: URL, environment: [String: String], launchAgents: URL? = nil, runner: CommandRunner = ProcessRunner(), uid: uid_t = getuid()) {
        label = Self.label(environment)
        plistURL = (launchAgents ?? homeDirectory(environment).appendingPathComponent("Library/LaunchAgents")).appendingPathComponent("\(label).plist")
        self.dataRoot = dataRoot
        self.runner = runner
        self.uid = uid
    }

    /// The reports of how something ended are still stored under this name.
    public static func label(_ environment: [String: String]) -> String {
        environment[QueueAgent.labelVariable].flatMap { $0.isEmpty ? nil : $0 } ?? defaultLabel
    }

    /// The old program removes the file when its switch or plan has ended.
    var exists: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    static let refusal = "a switch or plan that an older version registered has not ended; see `switch-at --status`, or end it with `switch-at --cancel`"
    private static let unreadable = "an older version registered a switch, but its registration cannot be read"

    /// nil when there is none.
    func status() -> String? {
        guard exists else { return nil }
        return ask("--status")?.text ?? "\(Self.unreadable); `switch-at --cancel` removes it"
    }

    func cancel() -> SwitchAtOutcome? {
        guard exists else { return nil }
        if let answer = ask("--cancel") {
            return SwitchAtOutcome(exit: answer.code == 0 ? .switched : .agentFailed, line: answer.text)
        }
        unlink(plistURL.path)
        _ = try? runner.run(QueueAgent.launchctl, ["bootout", "gui/\(uid)/\(label)"], timeout: 10)
        let gone = (try? runner.run(QueueAgent.launchctl, ["print", "gui/\(uid)/\(label)"], timeout: 10))?.exitCode == QueueAgent.notFound
        return gone && !exists ? SwitchAtOutcome(exit: .switched, line: "cancelled: \(Self.unreadable)")
            : SwitchAtOutcome(exit: .agentFailed, line: QueueAgent.notStopped)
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
