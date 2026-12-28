import Foundation
import Testing
@testable import CswapCore

/// Runs the built binary with a fake `cswap` on PATH. The real cswap is never reachable.
final class SwitchAtCLITests {
    let dir = temporaryDirectory()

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
        process.environment = ["PATH": "\(dir.path):/usr/bin:/bin", "HOME": dir.path].merging(environment) { $1 }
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

    @Test func `Switches and exits 0`() throws {
        try installFakeCswap(list: Self.list(99), after: Self.list(99, active: to))
        let result = try run(["switch-at", "--from", from, "--to", to, "--at", "99"])
        #expect(result.code == 0)
        let last = try #require(result.out.split(separator: "\n").last)
        #expect(last.wholeMatch(of: /\d{4}-\d\d-\d\dT\d\d:\d\d:\d\d\S+ switched: b@example.com is now active .*/) != nil)
        #expect(calls == ["list --json", "switch b@example.com --json", "list --json"])
    }

    @Test func `Dry run does not switch`() throws {
        try installFakeCswap(list: Self.list(99), after: Self.list(99))
        let result = try run(["switch-at", "--from", from, "--to", to, "--at", "99", "--dry-run"])
        #expect(result.code == 0)
        #expect(result.out.contains("would switch: "))
        #expect(calls == ["list --json"])
    }

    // MARK: - Plans

    /// No test gives a plan the default label, and none reaches launchd with a change.
    var planEnvironment: [String: String] { ["CSWAP_CONNECTOR_AGENT_LABEL": "com.example.unused", "CLAUDE_PLUGIN_DATA": dir.path] }

    @Test func `Dry run of a plan shows it and does not switch`() throws {
        try installFakeCswap(list: Self.list(99), after: Self.list(99))
        let result = try run(["switch-at", "--account", from, "--account", to, "--at", "95", "--until", "2098-01-01T00:00:00+00:00", "--dry-run"],
                             environment: planEnvironment)
        #expect(result.code == 0)
        #expect(result.out.contains("\n  1. a@example.com: 99% now, 7-day reset "))
        #expect(result.out.contains(", leaves at 95%\n"))
        #expect(result.out.contains("\n  R10 the end time passes: "))
        #expect(result.out.contains(" would switch: to b@example.com now\n"))
        #expect(calls == ["list --json"])
    }

    @Test func `A plan whose first account is not active registers nothing`() throws {
        try installFakeCswap(list: Self.list(50, active: to), after: Self.list(50))
        let result = try run(["switch-at", "--account", from, "--account", to, "--until", "2098-01-01T00:00:00+00:00", "--background"],
                             environment: planEnvironment)
        #expect(result.code == 4)
        #expect(result.out.contains("not started: the active account is b@example.com, not a@example.com"))
        #expect(calls == ["list --json"])
    }

    /// A plan of three accounts with one switch to make, so this run never reaches its end, where it would call `launchctl`.
    /// The end is tested in SwitchAgentTests with a fake launchctl.
    @Test func `A registered plan that is killed goes on without repeating its switch`() throws {
        let far = "2099-01-01T00:00:00+00:00"
        let list = { (active: String) in
            listJSON(active: active, [(from, 99.0), (to, 5), (third, 5)].map { Row(email: $0.0, seven: $0.1, sevenResets: far) })
        }
        try installFakeCswap(list: list(from), after: list(to))
        let store = PlanProgressStore(root: dir, label: "com.example.unused")

        try runUntil { store.load()?.current == to }
        let before = calls.count
        try runUntil { calls.count >= before + 2 }
        #expect(calls.filter { $0.hasPrefix("switch") } == ["switch b@example.com --json"])
        #expect(store.load()?.switches.map(\.to) == [to])
        #expect(store.load()?.ended == nil)
    }

    /// Runs what launchd runs, with three accounts, until `done`, then kills it.
    func runUntil(rules: PlanRules = .expiringFirst, _ done: () -> Bool) throws {
        let process = Process()
        process.executableURL = MCPTests.binary
        process.arguments = ["switch-at", "--rules", rules.rawValue, "--account", from, "--account", to, "--account", third,
                             "--until", "2099-01-01T00:00:00+00:00", "--interval", "1", "--registered"]
        process.environment = ["PATH": "\(dir.path):/usr/bin:/bin", "HOME": dir.path].merging(planEnvironment) { $1 }
        process.standardOutput = FileHandle.nullDevice
        try process.run()
        for _ in 0..<600 where !done() { Thread.sleep(forTimeInterval: 0.05) }
        kill(process.processIdentifier, SIGKILL)
        process.waitUntilExit()
        #expect(done())
    }

    /// HOME is the temporary folder, so the logs it reads are the ones written here.
    @Test func `A registered plan leaves an account at 100 percent only once its limit stopped a request`() throws {
        let far = "2099-01-01T00:00:00+00:00"
        let list = { (active: String) in
            listJSON(active: active, [(from, 100.0), (to, 5), (third, 5)].map { Row(email: $0.0, seven: $0.1, sevenResets: far) })
        }
        try installFakeCswap(list: list(from), after: list(to))
        let project = dir.appendingPathComponent(".claude/projects/p")
        try FileManager.default.createDirectory(at: project, withIntermediateDirectories: true)
        let store = PlanProgressStore(root: dir, label: "com.example.unused")

        try runUntil(rules: .everything) { store.load()?.notStopped == "100%" && calls.count >= 3 }
        #expect(!calls.contains { $0.hasPrefix("switch") })
        let error = FakeLogs.limitError("You've hit your weekly limit · resets Jan 1, 2099 at 8am (Asia/Taipei)", at: Date())
        try (error + "\n").write(to: project.appendingPathComponent("s.jsonl"), atomically: true, encoding: .utf8)
        try runUntil(rules: .everything) { store.load()?.current == to }
        #expect(calls.filter { $0.hasPrefix("switch") } == ["switch b@example.com --json"])
    }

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
        #expect(calls.filter { $0.hasPrefix("switch") } == ["switch b@example.com --json"])
    }

    @Test func `A question about a plan reaches the next prompt once, without cswap`() throws {
        try installFakeCswap(list: Self.list(50), after: Self.list(50))
        PlanQuestion(root: dir, label: "com.example.unused").write("the question")
        #expect(try run(["pending-hint"], environment: planEnvironment).out == "the question\n\n\(PlanQuestion.instruction)\n")
        #expect(try run(["pending-hint"], environment: planEnvironment).out == "")
        #expect(calls.isEmpty)
    }

    @Test func `Rules are recorded without cswap, and mistakes have an exit code`() throws {
        #expect(try run(["plan-rules", "--add", "leave b at 90", "--account", to, "--at", "90"], environment: planEnvironment).code == 0)
        #expect(try run(["plan-rules", "--list"], environment: planEnvironment).out.hasPrefix("1. leave b at 90 [carried out with: --account b@example.com --at 90, "))
        let wrong = try run(["plan-rules", "--remove", "7"], environment: planEnvironment)
        #expect(wrong.code == 2)
        #expect(wrong.err == "cswap-connector: there is no rule 7\n")
        #expect(calls.isEmpty)
    }

    @Test func `Only a registered plan can be replaced`() throws {
        try installFakeCswap(list: Self.list(50), after: Self.list(50))
        let result = try run(["switch-at", "--account", from, "--account", to, "--replace", "--dry-run"], environment: planEnvironment)
        #expect(result.code == 9)
        #expect(result.err.contains("no plan is running that could be replaced"))
        #expect(calls.isEmpty)
    }

    @Test func `The session start hook reports an ended run once`() throws {
        try installFakeCswap(list: Self.list(50), after: Self.list(50))
        EndReports(root: dir, label: "com.example.unused").write("the plan ended")
        #expect(try run(["session-context"], environment: planEnvironment).out.contains("the plan ended"))
        #expect(try !run(["session-context"], environment: planEnvironment).out.contains("the plan ended"))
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
        #expect(UsageStore(root: data).log()?.until != nil)
        #expect(UsageStore(root: data).readings().entries.map(\.email) == [from])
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

    @Test(arguments: [["session-context"], ["stop-failure"], ["pending-hint"], ["nonsense"], ["--help"], ["switch-at", "--help"]])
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
        let home = temporaryDirectory()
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

    @Test(arguments: [("switch-at", Int32(7)), ("session-context", 0), ("stop-failure", 0), ("pending-hint", 0), ("mcp", 0)])
    func `Only switch-at reports a failure in its exit code`(subcommand: String, code: Int32) throws {
        // A recent failed download, so the wrapper gives up without trying again.
        let data = temporaryDirectory()
        let manifest = try JSONSerialization.jsonObject(with: Data(contentsOf: Self.plugin.appendingPathComponent(".claude-plugin/plugin.json")))
        let version = try #require((manifest as? [String: Any])?["version"] as? String)
        let bin = data.appendingPathComponent("versions/\(version)")
        try FileManager.default.createDirectory(at: bin, withIntermediateDirectories: true)
        try String(Int(Date().timeIntervalSince1970)).write(to: bin.appendingPathComponent("last-download-failure"), atomically: true, encoding: .utf8)

        let result = try run(subcommand, environment: ["CLAUDE_PLUGIN_DATA": data.path])
        #expect(result.code == code)
        if subcommand == "switch-at" {
            #expect(result.err == "cswap-connector: binary download failed recently; retry in under 15 min\n")
        }
    }

    @Test func `A broken override is reported`() throws {
        let result = try run("switch-at", environment: ["CSWAP_CONNECTOR_BIN": "/nonexistent"])
        #expect(result.code == 7)
        #expect(result.err == "cswap-connector: CSWAP_CONNECTOR_BIN is not executable\n")
    }

    @Test func `The binary's exit code is passed on`() throws {
        let result = try run("switch-at", environment: ["CSWAP_CONNECTOR_BIN": MCPTests.binary.path])
        #expect(result.code == 2)
        #expect(result.err == "cswap-connector: --from is required\n")
    }

    @Test func `No hook starts switch-at`() throws {
        let hooks = try String(contentsOf: Self.plugin.appendingPathComponent("hooks/hooks.json"), encoding: .utf8)
        #expect(!hooks.contains("switch-at"))
    }
}
