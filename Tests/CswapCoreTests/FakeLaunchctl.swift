import Foundation
import Testing
@testable import CswapCore

/// A fake launchctl: `bootstrap` loads the job, `bootout` unloads it. It never starts a process.
final class FakeLaunchctl: CommandRunner, @unchecked Sendable {
    enum Trouble { case timeout, exit(Int32) }
    private let lock = NSRecursiveLock()
    var loaded = false
    /// More lines of `print`, such as whose job it is.
    var details = ""
    var running = false
    var bootstrapExit: Int32 = 0
    /// So many calls of `bootstrap` fail before it works.
    var bootstrapFailures = 0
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
            let text = "gui/501/test = {\n\tstate = \(running ? "running" : "not running")\n\(running ? "\tpid = 42\n" : "")\(details)}"
            return CommandResult(exitCode: loaded ? 0 : 113, stdout: Data((loaded ? text : "").utf8))
        case "bootstrap":
            if bootstrapFailures > 0 {
                bootstrapFailures -= 1
                return CommandResult(exitCode: 5, stdout: Data())
            }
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
