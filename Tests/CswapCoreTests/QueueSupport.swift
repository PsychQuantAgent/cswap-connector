import Foundation
@testable import CswapCore

let a = from, b = to, c = third
/// The weekly resets of a, b and c: Friday, Saturday and Sunday at 08:00.
let resetOf = [a: start + 4 * 86400, b: start + 5 * 86400, c: start + 6 * 86400]

/// The account list of cswap. `used` are percentages of the 7-day windows: nil is unknown, missing is 5%.
func queueList(active: String?, _ used: [String: Double?], resets: [String: Date?] = [:], five: [String: (used: Double, reset: Date)] = [:],
               missing: Set<String> = []) -> String {
    listJSON(active: active, [a, b, c].filter { !missing.contains($0) }.map { email in
        let percent = used[email] ?? 5
        let reset = resets[email] ?? resetOf[email]!
        return Row(email: email, five: five[email]?.used, seven: percent ?? 50, status: percent == nil ? "unavailable" : "ok",
                   fiveResets: five[email].map { SwitchAt.timestamp($0.reset) } ?? "", sevenResets: reset.map(SwitchAt.timestamp))
    })
}

/// Runs the queue against a cswap that behaves: `switch` makes the named account active.
/// Never replace it with the real cswap: frequent account switching can get accounts flagged.
/// The files are real, in a temporary folder. The clock moves only when a test moves it.
final class QueueHarness: CommandRunner, @unchecked Sendable {
    /// How one `cswap switch` goes.
    enum Behaviour { case works, fails, timesOut, worksButTimesOut }

    let root = temporaryDirectory()
    let launchctl = FakeLaunchctl()
    let logs = FakeLogs()
    private let lock = NSRecursiveLock()
    var clock = start
    var active: String? = a
    var used: [String: Double?] = [a: 50, b: 40, c: 20]
    var resets: [String: Date?] = [:]
    var five: [String: (used: Double, reset: Date)] = [:]
    var missing: Set<String> = []
    var readable = true
    var behaviour: [Behaviour] = []
    /// Runs in `cswap switch`, before it answers.
    var onSwitch: () -> Void = {}
    private(set) var switches: [String] = []
    private(set) var reads = 0
    private(set) var notices: [SwitchNotice] = []
    /// What `claude agents --json` prints. nil: it fails.
    var agents: String? = "[]"

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        lock.lock(); defer { lock.unlock() }
        if executable == "claude" {
            guard let agents else { throw CommandFailure.timedOut }
            return CommandResult(exitCode: 0, stdout: Data(agents.utf8))
        }
        if arguments.first == "list" {
            reads += 1
            guard readable else { throw CommandFailure.timedOut }
            return CommandResult(exitCode: 0, stdout: Data(queueList(active: active, used, resets: resets, five: five, missing: missing).utf8))
        }
        precondition(arguments.first == "switch", "the queue may only list and switch")
        switches.append(arguments[1])
        onSwitch()
        switch behaviour.isEmpty ? .works : behaviour.removeFirst() {
        case .works: active = arguments[1]
        case .fails: return CommandResult(exitCode: 1, stdout: Data(#"{"schemaVersion":1,"error":{"message":"Keychain locked"}}"#.utf8))
        case .timesOut: throw CommandFailure.timedOut
        case .worksButTimesOut: active = arguments[1]; throw CommandFailure.timedOut
        }
        return CommandResult(exitCode: 0, stdout: Data(#"{"schemaVersion":1,"switched":true}"#.utf8))
    }

    // MARK: - What is tested

    let environment = [QueueAgent.labelVariable: "com.example.queue-test"]
    var data: URL { root.appendingPathComponent("data") }
    var launchAgents: URL { root.appendingPathComponent("LaunchAgents") }
    var store: QueueStore { QueueStore(folder: root.appendingPathComponent("config/.cswap")) }
    var program = "/data/versions/0.8.0/cswap-connector"
    var agent: QueueAgent {
        QueueAgent(dataRoot: data, environment: environment, binary: program, cswap: "/opt/tools/cswap", launchAgents: launchAgents, runner: launchctl, uid: 501, sleep: { _ in })
    }
    /// Answers for the program of 0.7.0.
    lazy var oldProgram = StubRunner([:])
    var old: OldRegistration { OldRegistration(dataRoot: data, environment: environment, launchAgents: launchAgents, runner: oldProgram, uid: 501) }
    var reports: EndReports { EndReports(root: data, label: "com.example.queue-test") }
    var reader: Reader { Reader(runner: self, platformSupported: true) }
    var subject: QueueSwitch {
        QueueSwitch(store: store, reader: reader, switcher: AccountSwitcher(runner: self), agent: agent, old: old, reports: reports, logs: logs.folder,
                    announce: { self.notices.append($0); return nil }, now: { self.clock })
    }
    var hints: QueueHints { QueueHints(store: store, dataRoot: data, pluginRoot: "/plugin", now: { self.clock }) }
    func hook(isScript: Bool = false) -> QueueAskHook {
        QueueAskHook(queue: subject, hints: hints, sessions: WorkingSessions(runner: self), isScript: isScript)
    }

    init() { try! FileManager.default.createDirectory(at: data, withIntermediateDirectories: true) }

    // MARK: - Shorthands

    /// A stored queue, without a read of cswap that a test would have to count.
    func set(_ emails: [String] = [a, b, c], _ change: (inout Queue) -> Void = { _ in }) {
        var queue = Queue(emails, inUse: a, now: clock).noting(list, clock).queue
        change(&queue)
        store.withLock(waiting: 1, creating: true) {
            store.save(queue)
            store.setNextLook(clock)
        }
    }

    var list: [Account] { accounts(queueList(active: active, used, resets: resets, five: five, missing: missing)) }
    var queue: Queue? { store.queue }
    func pass(minutes: Double) { clock += minutes * 60 }
    var history: [SwitchRecord] { store.lastSwitches(100) }

    /// One end of an answer. Returns the line that the user sees, or nil.
    func breakLine(_ session: String = "s1", input: HookInput? = nil) -> String? {
        let output = hook().handle(input ?? HookInput(sessionID: session, error: nil, backgroundTasks: 0, sessionCrons: 0))
        guard !output.isEmpty else { return nil }
        let object = try! JSONSerialization.jsonObject(with: Data(output.utf8)) as! [String: Any]
        precondition(object.count == 1, "only systemMessage, or Claude would go on")
        return object["systemMessage"] as? String
    }

    /// Claude Code logs that the weekly limit of this account stopped a request.
    func stop(_ email: String) {
        logs.write([FakeLogs.limitError(FakeLogs.limitText(resets: (resets[email] ?? resetOf[email]!)!), at: clock)], at: clock)
    }
}
