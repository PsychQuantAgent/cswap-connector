import Foundation
import Testing
@testable import CswapCore

/// A fake launchctl: `bootstrap` loads the job, `bootout` unloads it. It never starts a process.
final class FakeLaunchctl: CommandRunner, @unchecked Sendable {
    enum Trouble { case timeout, exit(Int32) }
    private let lock = NSRecursiveLock()
    var loaded = false
    var running = false
    var bootstrapExit: Int32 = 0
    /// `print` does not say whether the job exists.
    var printTrouble: Trouble?
    var bootoutWorks = true
    /// Makes calls from several threads overlap.
    var delay: TimeInterval = 0
    /// What the job does as soon as launchd starts it.
    var onStart: () -> Void = {}
    private(set) var calls: [[String]] = []

    func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
        #expect(executable == "/bin/launchctl")
        Thread.sleep(forTimeInterval: delay)
        lock.lock(); defer { lock.unlock() }
        calls.append(arguments)
        switch arguments.first {
        case "print":
            switch printTrouble {
            case .timeout: throw CommandFailure.timedOut
            case .exit(let code): return CommandResult(exitCode: code, stdout: Data())
            case nil: break
            }
            let text = "gui/501/test = {\n\tstate = \(running ? "running" : "not running")\n\(running ? "\tpid = 42\n" : "")}"
            return CommandResult(exitCode: loaded ? 0 : 113, stdout: Data((loaded ? text : "").utf8))
        case "bootstrap":
            guard bootstrapExit == 0 else { return CommandResult(exitCode: bootstrapExit, stdout: Data()) }
            loaded = true
            running = true
            onStart()
        case "bootout":
            guard bootoutWorks else { return CommandResult(exitCode: 5, stdout: Data()) }
            loaded = false
            running = false
        default:
            Issue.record("unexpected launchctl call: \(arguments)")
        }
        return CommandResult(exitCode: 0, stdout: Data())
    }

    var changes: [[String]] { calls.filter { $0.first != "print" } }
}

struct SwitchAgentTests {
    static let label = "com.example.switch-at-test"
    let root = temporaryDirectory()
    let launchctl = FakeLaunchctl()
    let options = SwitchAtOptions(from: from, to: to, at: 99, until: start + 6 * 3600, interval: 60, dryRun: false)

    var agent: SwitchAgent { agent(at: start) }

    func agent(at now: Date) -> SwitchAgent {
        SwitchAgent(label: Self.label, launchAgents: root.appendingPathComponent("LaunchAgents"), dataRoot: root.appendingPathComponent("data"),
                    runner: launchctl, uid: 501, now: { now }, sleep: { Thread.sleep(forTimeInterval: min($0, 0.005)) })
    }

    /// Another process that holds the lock. Closing the file releases it.
    func holdLock() throws -> FileHandle {
        try FileManager.default.createDirectory(at: agent.dataRoot, withIntermediateDirectories: true)
        let fd = open(agent.lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        try #require(flock(fd, LOCK_EX) == 0)
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    func log(_ text: String) {
        try! text.write(to: agent.logURL, atomically: false, encoding: .utf8)
    }

    func register(_ agent: SwitchAgent? = nil, environment: [String: String] = [:]) -> Result<String, SwitchAgentError> {
        launchctl.onStart = { self.log("T1 will switch\n") }
        return (agent ?? self.agent).register(options, binary: "/data/bin/cswap-connector", cswap: "/opt/tools/cswap", environment: environment)
    }

    func plist() throws -> [String: Any] {
        try #require(try PropertyListSerialization.propertyList(from: Data(contentsOf: agent.plistURL), format: nil) as? [String: Any])
    }

    @Test func `Registering writes the LaunchAgent and starts it`() throws {
        let line = try register(environment: ["CLAUDE_CONFIG_DIR": "/config", "SECRET": "x", "PATH": "/somewhere"]).get()
        #expect(line.hasPrefix("registered: will switch from a@example.com to b@example.com when a@example.com reaches 99%"))
        #expect(launchctl.changes == [["bootstrap", "gui/501", agent.plistURL.path]])

        let plist = try plist()
        #expect(plist["Label"] as? String == Self.label)
        #expect(plist["RunAtLoad"] as? Bool == true)
        #expect(plist["KeepAlive"] as? [String: Bool] == ["SuccessfulExit": false])
        #expect(plist["StandardOutPath"] as? String == agent.logURL.path)
        #expect(plist["StandardErrorPath"] as? String == agent.logURL.path)
        #expect(plist["ProgramArguments"] as? [String] == ["/data/bin/cswap-connector", "switch-at"] + options.registeredArguments)
        #expect(plist["EnvironmentVariables"] as? [String: String] == [
            "PATH": "/opt/tools:/usr/bin:/bin:/usr/sbin:/sbin",
            "CLAUDE_CONFIG_DIR": "/config",
            "CLAUDE_PLUGIN_DATA": root.appendingPathComponent("data").path,
            SwitchAgent.labelVariable: Self.label,
        ])
    }

    @Test func `The end time is absolute in the LaunchAgent`() throws {
        _ = register()
        let arguments = try #require(try plist()["ProgramArguments"] as? [String])
        let index = try #require(arguments.firstIndex(of: "--until"))
        #expect(AccountsBlock.parseDate(arguments[index + 1]) == options.until)
    }

    @Test func `Only one can be registered`() throws {
        _ = register()
        guard case .failure(let error) = register() else { Issue.record("expected a failure"); return }
        #expect(error.message.hasPrefix("one is already registered: from a@example.com to b@example.com at 99%, until "))
        #expect(error.message.hasSuffix("; remove it with `switch-at --cancel`"))
        #expect(!error.message.contains("\n"))
        #expect(launchctl.changes.count == 1)
    }

    @Test func `One that stopped but resumes at the next login still counts`() {
        _ = register()
        launchctl.running = false
        launchctl.loaded = false
        guard case .failure = register() else { Issue.record("expected a failure"); return }
    }

    @Test func `One that has ended is replaced`() throws {
        _ = register()
        agent.removeFile()
        launchctl.running = false
        #expect(throws: Never.self) { try register().get() }
        #expect(launchctl.changes.map(\.first) == ["bootstrap", "bootout", "bootstrap"])

        // Stopped, and its end time has passed.
        launchctl.running = false
        let later = agent(at: start + 7 * 3600)
        let result = later.register(SwitchAtOptions(from: from, to: to, at: 99, until: start + 9 * 3600, interval: 60, dryRun: false),
                                    binary: "/b", cswap: "/c/cswap", environment: [:])
        #expect(throws: Never.self) { try result.get() }
    }

    @Test func `A failed registration leaves nothing behind`() {
        launchctl.bootstrapExit = 5
        guard case .failure(let error) = register() else { Issue.record("expected a failure"); return }
        #expect(error.message.hasPrefix("launchd did not accept the LaunchAgent (launchctl exit code 5)"))
        #expect(!FileManager.default.fileExists(atPath: agent.plistURL.path))
    }

    @Test func `A job that never starts is removed`() {
        launchctl.onStart = { launchctl.running = false }
        let result = agent.register(options, binary: "/b", cswap: "/c/cswap", environment: [:])
        guard case .failure = result else { Issue.record("expected a failure"); return }
        #expect(!launchctl.loaded)
        #expect(!FileManager.default.fileExists(atPath: agent.plistURL.path))
    }

    @Test func `A job that ends at once is reported`() throws {
        launchctl.onStart = {
            log("T1 will switch\nT2 switched: b@example.com is now active\n")
            agent.removeFile()
            launchctl.running = false
        }
        let line = try agent.register(options, binary: "/b", cswap: "/c/cswap", environment: [:]).get()
        #expect(line == "ended at once: T2 switched: b@example.com is now active")
    }

    @Test func `Status`() throws {
        #expect(agent.status() == "nothing is registered")
        _ = register()
        log("T1 will switch\nT2 a@example.com 97%, b@example.com 5%\n")
        let until = SwitchAt.timestamp(options.until!)
        let log = "\nlog: \(agent.logURL.path)\nlast line: T2 a@example.com 97%, b@example.com 5%"
        #expect(agent.status() == "registered and running: from a@example.com to b@example.com at 99%, until \(until)" + log)
        launchctl.running = false
        #expect(agent.status().hasPrefix("registered, waiting for launchd to start it again: from a@example.com"))
        launchctl.loaded = false
        #expect(agent.status() == "registered but not running, starts again at the next login: from a@example.com to b@example.com at 99%, until \(until)" + log)
        agent.removeFile()
        launchctl.loaded = false
        #expect(agent.status() == "nothing is registered; the last one ended with:\n  T2 a@example.com 97%, b@example.com 5%")
    }

    @Test func `Cancel stops and removes it`() throws {
        #expect(try agent.cancel().get() == "nothing is registered")
        _ = register()
        let line = try agent.cancel().get()
        #expect(line.hasPrefix("cancelled: from a@example.com to b@example.com at 99%, until "))
        #expect(!launchctl.loaded)
        #expect(!FileManager.default.fileExists(atPath: agent.plistURL.path))
        #expect(launchctl.changes.last == ["bootout", "gui/501/\(Self.label)"])
    }

    // MARK: - Two commands at once

    @Test func `Of several registrations at once, one wins and the others report it`() {
        launchctl.delay = 0.02
        let options = options
        nonisolated(unsafe) let shared = agent
        nonisolated(unsafe) var results: [Result<String, SwitchAgentError>?] = [nil, nil, nil, nil]
        let guardResults = NSLock()
        let done = DispatchGroup()
        for index in 0..<4 {
            done.enter()
            Thread.detachNewThread {
                let result = shared.register(options, binary: "/b", cswap: "/c/cswap", environment: [:])
                guardResults.withLock { results[index] = result }
                done.leave()
            }
        }
        done.wait()
        let errors = results.compactMap { result -> String? in
            if case .failure(let error)? = result { return error.message }
            return nil
        }
        #expect(errors.count == 3)
        #expect(errors.allSatisfy { $0.hasPrefix("one is already registered: from a@example.com to b@example.com") }, "\(errors)")
        #expect(launchctl.changes.map(\.first) == ["bootstrap"])
        #expect(launchctl.running)
    }

    @Test func `Register and cancel change nothing while another command holds the lock`() throws {
        let held = try holdLock()
        guard case .failure(let refused) = register(), case .failure(let cancelled) = agent.cancel() else {
            Issue.record("expected failures"); return
        }
        #expect(refused.message == "another `switch-at --background` or `--cancel` is still running; try again")
        #expect(cancelled == refused)
        #expect(launchctl.calls.isEmpty)
        try held.close()
        #expect(throws: Never.self) { try register().get() }
    }

    @Test func `A run that ends while the lock is held still removes its file`() throws {
        _ = register()
        let held = try holdLock()
        agent.finish()
        #expect(!FileManager.default.fileExists(atPath: agent.plistURL.path))
        // The holder removes the job, or the run's exit code 0 leaves it stopped.
        #expect(launchctl.changes.map(\.first) == ["bootstrap"])
        try held.close()
    }

    @Test func `A job that ends at once is also removed from launchd`() throws {
        launchctl.onStart = { log("T2 switched: x\n"); agent.removeFile() }
        _ = try agent.register(options, binary: "/b", cswap: "/c/cswap", environment: [:]).get()
        #expect(!launchctl.loaded)
    }

    // MARK: - launchd does not answer

    static let troubles: [FakeLaunchctl.Trouble] = [.timeout, .exit(112), .exit(1)]

    @Test(arguments: troubles)
    func `Cancel never reports success when launchd does not answer`(trouble: FakeLaunchctl.Trouble) {
        launchctl.printTrouble = trouble
        guard case .failure(let nothing) = agent.cancel() else { Issue.record("expected a failure"); return }
        #expect(nothing.message == "launchd did not say whether a switch is running; try again")

        launchctl.printTrouble = nil
        _ = register()
        launchctl.printTrouble = trouble
        guard case .failure(let error) = agent.cancel() else { Issue.record("expected a failure"); return }
        #expect(error.message == "could not confirm that the switch stopped; it may still be running, so run `switch-at --cancel` again")
    }

    @Test func `A job that cannot be stopped is not reported as cancelled, and stays visible`() throws {
        _ = register()
        launchctl.bootoutWorks = false
        guard case .failure = agent.cancel() else { Issue.record("expected a failure"); return }
        #expect(agent.status().hasPrefix("a switch is still running without its LaunchAgent file; stop it with `switch-at --cancel`"))
        launchctl.bootoutWorks = true
        #expect(try agent.cancel().get() == "cancelled: a run without a LaunchAgent file")
        #expect(!launchctl.loaded)
    }

    @Test(arguments: troubles)
    func `Nothing is registered when launchd does not answer`(trouble: FakeLaunchctl.Trouble) {
        launchctl.printTrouble = trouble
        guard case .failure(let error) = register() else { Issue.record("expected a failure"); return }
        #expect(error.message == "launchd did not say whether a switch is running; try again")
        #expect(launchctl.changes.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: agent.plistURL.path))
    }

    @Test func `Status says when launchd does not answer`() {
        _ = register()
        launchctl.printTrouble = .timeout
        #expect(agent.status().hasPrefix("registered, but launchd did not say whether it is running: from a@example.com"))
        agent.removeFile()
        #expect(agent.status().hasPrefix("launchd did not say whether a switch is running"))
    }

    @Test func `Finishing removes the file before the job`() {
        _ = register()
        agent.finish()
        #expect(!FileManager.default.fileExists(atPath: agent.plistURL.path))
        #expect(!launchctl.loaded)
        #expect(FileManager.default.fileExists(atPath: agent.logURL.path))
    }

    @Test func `The default label is not the test label`() {
        #expect(SwitchAgent.defaultLabel == "com.psychquantagent.cswap-connector.switch-at")
    }
}
