import Foundation
import Testing
@testable import CswapCore

/// Runs the built binary with a fake `cswap` on PATH. The real cswap is never reachable.
final class SwitchAtCLITests {
    let dir = programFolder()

    /// The fake lists `list` until `switch` is called, and `after` from then on.
    func installFakeCswap(list: String, after: String) throws {
        try list.write(to: dir.appendingPathComponent("list"), atomically: true, encoding: .utf8)
        try after.write(to: dir.appendingPathComponent("after"), atomically: true, encoding: .utf8)
        let script = dir.appendingPathComponent("cswap")
        try """
        #!/bin/sh
        cd "\(dir.path)" || exit 99
        echo "$*" >> calls
        case "$1" in
          list) if [ -f switched ]; then cat after; else cat list; fi ;;
          switch) touch switched; echo '{"schemaVersion":1,"switched":true}' ;;
          *) exit 99 ;;
        esac
        """.write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    func run(_ arguments: [String], environment: [String: String] = [:]) throws -> (code: Int32, out: String, err: String) {
        let process = Process()
        process.executableURL = MCPTests.binary
        process.arguments = arguments
        // Never the real launchctl, and never the label of the user's own queue.
        let fake = dir.appendingPathComponent("launchctl")
        try "#!/bin/sh\ncase \"$1\" in print) exit 113 ;; esac\n".write(to: fake, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: fake.path)
        process.environment = ["PATH": "\(dir.path):/usr/bin:/bin", "HOME": dir.path, "CSWAP_CONNECTOR_AGENT_LABEL": "com.example.unused"].merging(environment) { $1 }
        let out = Pipe(), err = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = out
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        return (process.terminationStatus,
                String(decoding: out.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self),
                String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    var calls: [String] {
        ((try? String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    }

    static func list(_ a: Double, active: String = from) -> String {
        let far = "2099-01-01T00:00:00+00:00"
        return listJSON(active: active, [Row(email: from, seven: a, sevenResets: far), Row(email: to, seven: 5, sevenResets: far)])
    }

    // spectra-scenario: switch-at / Second registration / Said before anything about the usage
    @Test func `What is registered already is said before cswap is read`() throws {
        try installFakeCswap(list: Self.list(99, active: to), after: Self.list(99))
        var queue = Queue([from, to], inUse: from, now: Date())
        queue.once = true
        queue.rules = Queue.Rules(leaveAt: 95, goOnWithoutAnswer: true, exact: true)
        let store = QueueStore(environment: ["HOME": dir.path])
        _ = store.withLock(waiting: 1, creating: true) { store.save(queue) }
        let result = try run(["switch-at", "--from", from, "--to", to, "--at", "99", "--background"])
        #expect(result.code == 9 && result.err.contains("one is already registered: from \(from) to \(to) at 95%"))
        #expect(calls.isEmpty)
    }

    @Test func `Switches and exits 0`() throws {
        try installFakeCswap(list: Self.list(99), after: Self.list(99, active: to))
        let result = try run(["switch-at", "--from", from, "--to", to, "--at", "99"])
        #expect(result.code == 0)
        let last = try #require(result.out.split(separator: "\n").last)
        #expect(last.wholeMatch(of: /\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\S+ switched: b@example.com is now active .*/) != nil)
        #expect(calls == ["list --json", "list --json", "switch 2 --json", "list --json"])
    }

    // spectra-scenario: account-identity / The numbers changed since they were shown / One switch by number
    @Test func `A number that the queue has shown for another account is refused once`() throws {
        let far = "2099-01-01T00:00:00+00:00"
        func list(_ keys: [String]) -> String { listJSON(active: from, keys.map { Row(email: $0, seven: 50, sevenResets: far) }) }
        try installFakeCswap(list: list([from, to, third]), after: "")
        #expect(try run(["queue", "set", "1", "2", "3"]).code == 0)
        try installFakeCswap(list: list([from, third, to]), after: "")
        let arguments = ["switch-at", "--from", "1", "--to", "3", "--at", "99", "--dry-run"]
        let refused = try run(arguments)
        #expect(refused.code == 2 && refused.err.contains("the numbers have changed"))
        let second = try run(arguments)
        #expect(second.code == 8 && second.out.contains("\(to) 50%"))
    }

    @Test func `Dry run does not switch`() throws {
        try installFakeCswap(list: Self.list(99), after: Self.list(99))
        let result = try run(["switch-at", "--from", from, "--to", to, "--at", "99", "--dry-run"])
        #expect(result.code == 0)
        #expect(result.out.contains("would switch: "))
        #expect(calls == ["list --json"])
    }

    /// A label nobody uses. No test registers anything with launchd through the built program.
    var trialEnvironment: [String: String] { ["CSWAP_CONNECTOR_AGENT_LABEL": "com.example.unused", "CLAUDE_PLUGIN_DATA": dir.path] }

    @Test func `One switch at 100 percent waits for the logged error`() throws {
        try installFakeCswap(list: Self.list(100), after: Self.list(100, active: to))
        let arguments = ["switch-at", "--from", from, "--to", to, "--at", "100", "--interval", "1", "--until"]
        #expect(try run(arguments + [SwitchAt.timestamp(Date() + 3)]).code == 5)
        #expect(!calls.contains { $0.hasPrefix("switch") })

        // Dated a little later than the start of the next run.
        let project = dir.appendingPathComponent(".claude/projects/p"), log = project.appendingPathComponent("s.jsonl")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let error = FakeLogs.limitError("You've hit your weekly limit · resets Jan 1, 2099 at 8am (Asia/Taipei)", at: Date() + 60)
        try (error + "\n").write(to: log, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.modificationDate: Date() + 60], ofItemAtPath: log.path)
        #expect(try run(arguments + ["2098-01-01T00:00:00+00:00"]).code == 0)
        #expect(calls.filter { $0.hasPrefix("switch") } == ["switch 2 --json"])
    }

    @Test func `Rules are recorded without cswap, and mistakes have an exit code`() throws {
        #expect(try run(["plan-rules", "--add", "leave b at 90", "--account", to, "--at", "90"], environment: trialEnvironment).code == 0)
        #expect(try run(["plan-rules", "--list"], environment: trialEnvironment).out.hasPrefix("1. leave b at 90 [stands for: --account b@example.com --at 90, "))
        let wrong = try run(["plan-rules", "--remove", "7"], environment: trialEnvironment)
        #expect(wrong.code == 2)
        #expect(wrong.err == "cswap-connector: there is no rule 7\n")
        #expect(calls.isEmpty)
    }

    @Test func `The session start hook reports an ended run once`() throws {
        try installFakeCswap(list: Self.list(50), after: Self.list(50))
        EndReports(root: dir, label: "com.example.unused").write("the queue ended")
        #expect(try run(["session-context"], environment: trialEnvironment).out.contains("the queue ended"))
        #expect(try !run(["session-context"], environment: trialEnvironment).out.contains("the queue ended"))
    }

    /// Everything the estimate stores must follow `HOME`, or tests would write to the real plugin data.
    @Test func `The session start shows the estimate from the logs`() throws {
        try installFakeCswap(list: Self.list(94), after: Self.list(94))
        let project = dir.appendingPathComponent(".claude/projects/-secret-project")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        try (FakeLogs.answer("m1", at: Date() - 600) + "\n").write(to: project.appendingPathComponent("s.jsonl"), atomically: true, encoding: .utf8)
        let data = dir.appendingPathComponent(".claude/plugins/data/cswap-connector")

        #expect(try run(["session-context"]).out.contains("    estimate: "))
        #expect(try run(["usage-update"]).code == 0)
        // The session start has started one too. While that one reads, ours leaves the work to it.
        for _ in 0..<200 where UsageStore(root: data).log()?.until == nil { usleep(50_000) }
        #expect(UsageStore(root: data).log()?.until != nil)
        #expect(UsageStore(root: data).readings().entries.map(\.id.stored) == [from])
        #expect(try !FileManager.default.contentsOfDirectory(atPath: data.path).joined().contains("secret"))
    }

    @Test func `Status of a label nobody uses`() throws {
        let result = try run(["switch-at", "--status"], environment: ["CSWAP_CONNECTOR_AGENT_LABEL": "com.example.unused", "CLAUDE_PLUGIN_DATA": dir.path])
        #expect(result.code == 0)
        #expect(result.out == "nothing is registered\n")
    }

    @Test func `Background with wrong accounts registers nothing`() throws {
        try installFakeCswap(list: Self.list(50), after: Self.list(50))
        let result = try run(["switch-at", "--from", from, "--to", "nobody@example.com", "--at", "99", "--background"],
                             environment: ["CSWAP_CONNECTOR_AGENT_LABEL": "com.example.unused"])
        #expect(result.code == 2)
        #expect(calls == ["list --json"])
    }

    @Test func `Wrong arguments exit 2 with one line`() throws {
        let result = try run(["switch-at", "--from", from, "--to", to, "--at", "10"])
        #expect(result.code == 2)
        #expect(result.out.isEmpty)
        #expect(result.err == "cswap-connector: --at must be a number from 40 to 99.9, or 100\n")
    }

    @Test func `Missing cswap exits 7`() throws {
        let result = try run(["switch-at", "--from", from, "--to", to, "--at", "99"])
        #expect(result.code == 7)
        #expect(result.err == "cswap-connector: cswap not found; install claude-swap to see account usage\n")
    }

    @Test(arguments: [["session-context"], ["stop-failure"], ["pending-hint"], ["nonsense"], ["--help"], ["switch-at", "--help"], ["queue", "--help"], ["queue-ask"]])
    func `Everything else still exits 0`(arguments: [String]) throws {
        #expect(try run(arguments).code == 0)
    }
}

/// Runs the plugin's wrapper script; no test reaches the network.
struct WrapperTests {
    static let plugin = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .appendingPathComponent("plugins/cswap-connector")

    func run(_ subcommand: String, environment: [String: String]) throws -> (code: Int32, err: String) {
        let process = Process()
        process.executableURL = Self.plugin.appendingPathComponent("bin/cswap-connector-wrapper.sh")
        process.arguments = [subcommand]
        let home = programFolder()
        // First on PATH, so that no download can reach the network.
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("curl"), withDestinationURL: URL(fileURLWithPath: "/usr/bin/false"))
        process.environment = ["PATH": "\(home.path):/usr/bin:/bin:/usr/sbin", "HOME": home.path].merging(environment) { $1 }
        let err = Pipe()
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = err
        try process.run()
        process.waitUntilExit()
        return (process.terminationStatus, String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self))
    }

    @Test(arguments: [("switch-at", Int32(7)), ("session-context", 0), ("stop-failure", 0), ("pending-hint", 0), ("mcp", 0), ("queue-ask", 0), ("queue", 7)])
    func `Only the commands report a failure in its exit code`(subcommand: String, code: Int32) throws {
        // A recent failed download, so the wrapper gives up without trying again.
        let data = temporaryDirectory()
        let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.plugin.appendingPathComponent(".claude-plugin/plugin.json")))
        let version = try #require((manifest as? [String: Any])?["version"] as? String)
        let bin = data.appendingPathComponent("versions/\(version)")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try String(Int(Date().timeIntervalSince1970)).write(to: bin.appendingPathComponent("last-download-failure"), atomically: true, encoding: .utf8)

        let result = try run(subcommand, environment: ["CLAUDE_PLUGIN_DATA": data.path])
        #expect(result.code == code)
        if code != 0 {
            #expect(result.err == "cswap-connector: binary download failed recently; retry in under 15 min\n")
        }
    }

    @Test func `A broken override is reported`() throws {
        let result = try run("switch-at", environment: ["CSWAP_CONNECTOR_BIN": "/nonexistent"])
        #expect(result.code == 7)
        #expect(result.err == "cswap-connector: CSWAP_CONNECTOR_BIN is not executable\n")
    }

    // spectra-scenario: switch-at / Binary cannot be installed / An override that cannot be started
    @Test(arguments: [("switch-at", Int32(7)), ("queue", 7), ("plan-rules", 7), ("queue-ask", 0), ("stop-failure", 0), ("pending-hint", 0)])
    func `An override that cannot be started is reported`(subcommand: String, code: Int32) throws {
        // Marked as a program, but no processor of this Mac can run it.
        let file = temporaryDirectory().appendingPathComponent("broken")
        try Data([0xcf, 0xfa, 0xed, 0xfe, 0, 0, 0, 0] + [UInt8](repeating: 0, count: 64)).write(to: file)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: file.path)
        let result = try run(subcommand, environment: ["CSWAP_CONNECTOR_BIN": file.path])
        #expect(result.code == code, "\(result)")
        #expect(code == 0 || result.err.hasSuffix("cswap-connector: CSWAP_CONNECTOR_BIN could not be started\n"), "\(result)")
    }

    @Test func `The binary's exit code is passed on`() throws {
        let result = try run("switch-at", environment: ["CSWAP_CONNECTOR_BIN": MCPTests.binary.path])
        #expect(result.code == 2)
        #expect(result.err == "cswap-connector: --from is required\n")
    }

    @Test func `No hook starts switch-at`() throws {
        let hooks = try String(contentsOf: Self.plugin.appendingPathComponent("hooks/hooks.json"), encoding: .utf8)
        #expect(!hooks.contains("switch-at") && !hooks.contains("queue-step"))
        #expect(!hooks.contains(#"wrapper.sh\" queue"#) && !hooks.contains(#"["queue"]"#))
    }
}
