import Foundation
import Testing
@testable import CswapCore

struct ReaderTests {
    @Test func `Decodes accounts from cswap list`() throws {
        let (r, _) = reader(list: .result(0, Fixture.text("list_ok.json")))
        let accounts = try r.accounts().get()
        #expect(accounts.map(\.number) == [1, 2, 3])
        #expect(accounts[2].active == true)
    }

    // spec-example: cswap-reader / rejected schema versions
    // spec-example: cswap-reader / failure messages
    @Test(arguments: [
        ("{\"schemaVersion\":2,\"accounts\":[]}", Int32(0), "unsupported cswap JSON schemaVersion 2; update cswap-connector"),
        ("{\"accounts\":[]}", Int32(0), "unsupported cswap JSON schemaVersion missing; update cswap-connector"),
        ("{\"schemaVersion\":1,\"error\":{\"message\":\"lock busy\"}}", Int32(1), "cswap error: lock busy"),
        ("not json at all", Int32(1), "cswap error: exit code 1"),
    ])
    func `Each failure maps to its fixed message`(output: String, code: Int32, message: String) {
        let (r, _) = reader(list: .result(code, output))
        #expect(r.accounts() == .failure(failure(message)))
        #expect(failOpenLine(failure(message)) == "cswap-connector: \(message)")
    }

    @Test func `Schema mismatch decodes no accounts`() {
        let (r, _) = reader(list: .result(0, "{\"schemaVersion\":2,\"accounts\":[{\"number\":1,\"email\":\"x@example.com\"}]}"))
        guard case .failure(.unsupportedSchema("2")) = r.accounts() else {
            Issue.record("expected schema failure")
            return
        }
    }

    // spec-example: cswap-reader / failure messages
    @Test func `cswap not found`() {
        let (r, _) = reader(list: .failure(.notFound))
        #expect(r.accounts() == .failure(.cswapNotFound))
        #expect(ReaderFailure.cswapNotFound.message == "cswap not found; install claude-swap to see account usage")
    }

    // spec-example: cswap-reader / failure messages
    @Test func `Unsupported platform never runs cswap`() {
        let stub = StubRunner(["list": .result(0, Fixture.text("list_ok.json"))])
        let r = Reader(runner: stub, platformSupported: false)
        #expect(r.accounts() == .failure(.unsupportedPlatform))
        #expect(stub.calls.isEmpty)
        #expect(ReaderFailure.unsupportedPlatform.message == "unsupported platform")
    }

    // spec-example: cswap-reader / failure messages
    @Test func `Timeout maps to the timeout message`() {
        let (r, _) = reader(list: .failure(.timedOut))
        #expect(r.accounts() == .failure(.timedOut))
        #expect(ReaderFailure.timedOut.message == "cswap did not answer within 5 s")
    }

    // spec-example: cswap-reader / a child that sleeps for 30 seconds
    @Test func `Timeout terminates the child`() throws {
        let dir = temporaryDirectory()
        let script = dir.appendingPathComponent("cswap")
        let pidFile = dir.appendingPathComponent("pid")
        try "#!/bin/sh\necho $$ > \(pidFile.path)\nexec sleep 30\n".write(to: script, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)

        let started = Date()
        #expect(throws: CommandFailure.timedOut) {
            _ = try ProcessRunner(searchPath: dir.path).run("cswap", ["list", "--json"], timeout: 1)
        }
        #expect(Date().timeIntervalSince(started) < 4)
        let pid = try #require(Int32(String(contentsOf: pidFile, encoding: .utf8).trimmingCharacters(in: .whitespacesAndNewlines)))
        #expect(kill(pid, 0) != 0, "child process is still running")
    }

    // spec-example: cswap-reader / outcomes
    @Test func `Exit code 3 without any output is blocked`() {
        let (r, _) = reader(auto: .result(3, ""))
        #expect(r.switchPreview() == .success(.blocked))
    }

    // spec-example: cswap-reader / a line break in cswap's message
    @Test func `A line break in cswap's message stays on one line`() {
        let (r, _) = reader(list: .result(1, #"{"schemaVersion":1,"error":{"message":"first\nsecond"}}"#))
        guard case .failure(let failure) = r.accounts() else {
            Issue.record("expected a failure")
            return
        }
        #expect(failure.message == #"cswap error: first\u000asecond"#)
    }

    // spec-example: cswap-reader / outcomes
    @Test(arguments: [
        ("dryrun_switch.jsonl", Int32(0), SwitchPreview.switchTo(AccountRef(number: 2, email: "b@example.com"), trigger: "at-limit")),
        ("dryrun_noswitch.jsonl", Int32(2), SwitchPreview.noSwitch(reason: "below-threshold")),
        ("dryrun_blocked.jsonl", Int32(3), SwitchPreview.blocked),
    ])
    func `Dry-run outcomes`(fixture: String, code: Int32, expected: SwitchPreview) {
        let (r, stub) = reader(auto: .result(code, Fixture.text(fixture)))
        #expect(r.switchPreview() == .success(expected))
        #expect(stub.calls == [Reader.dryRunArguments])
    }

    @Test func `Only read-only invocations exist`() throws {
        #expect(Reader.listArguments == ["list", "--json"])
        #expect(Reader.dryRunArguments == ["auto", "--once", "--dry-run", "--json"])
        #expect(Reader.configArguments == ["config", "list", "--json"])
        // `Reader` can run only a member of this closed list.
        #expect(Invocation.allCases.map(\.arguments) == [
            ["list", "--json"],
            ["auto", "--once", "--dry-run", "--json"],
            ["config", "list", "--json"],
        ])

        // Scan the package sources: one place calls the runner, one place starts a
        // process, and no argument list for a state-changing command exists.
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(!files.isEmpty)
        let forbidden = try Self.stateChangingArguments()
        var checked = 0
        for file in files {
            let text = try String(contentsOf: file, encoding: .utf8)
            #expect(text.firstMatch(of: forbidden) == nil, "\(file.lastPathComponent) builds a state-changing cswap argument list")
            #expect(!text.contains("--force"), "\(file.lastPathComponent) mentions --force")
            checked += 1
        }
        #expect(checked == files.count)
        let all = try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        #expect(all.components(separatedBy: "runner.run(").count - 1 == 1, "cswap is run from more than one place")
        #expect(all.components(separatedBy: "Process()").count - 1 == 1, "a process is started from more than one place")
    }

    // spec-example: cswap-reader / argument lists the source guard accepts and rejects
    @Test(arguments: [
        (#"["config", "list", "--json"]"#, false),
        (#"["config", "set", "autoswitch.threshold", "80"]"#, true),
        (#"["config", "unset", "autoswitch.threshold"]"#, true),
        (#"["config"]"#, true),
        (#"["switch", "2"]"#, true),
        (#"["threshold", "2", "80"]"#, true),
        (#"["disable", "2"]"#, true),
        // Not in the spec's table: near misses of the allowed config and dry-run calls.
        (#"["config", "list"]"#, true),
        (#"["config", "list", "--json", "--debug"]"#, true),
        (#"["auto", "--once", "--dry-run", "--json"]"#, false),
        (#"["auto", "--once", "--json"]"#, true),
        // A comment does not hide a command, and a dictionary key is not an argument list.
        (#"["switch" /* target follows */, "2"]"#, true),
        (#"[/* command */ "config", "unset", "autoswitch.threshold"]"#, true),
        ("[ // command\n \"disable\", \"2\"]", true),
        (#"["threshold": 70]"#, false),
    ])
    func `The source guard rejects state-changing argument lists`(source: String, rejected: Bool) throws {
        let forbidden = try Self.stateChangingArguments()
        #expect((source.firstMatch(of: forbidden) != nil) == rejected)
    }

    /// Matches an array literal that starts with a cswap subcommand which can change state, e.g.
    /// `["switch", ...]`, also with comments before or after it. `config` and `auto` are allowed
    /// only as the exact lists `Reader` holds. A dictionary literal (`["threshold": 70]`) does not match.
    private static func stateChangingArguments() throws -> Regex<AnyRegexOutput> {
        let gap = #"(?:\s|/\*(?:[^*]|\*(?!/))*\*/|//[^\n]*\n)*"#
        let commands = "switch|run|rc|desktop|add|add-token|login|remove|rm|disable|enable|threshold|priority|map|unmap|alias|swap|move|unclaimed|export|import|import-usage|menubar|upgrade|update|purge|--switch-to|--switch"
        let configList = #"\s*,\s*"list"\s*,\s*"--json"\s*\]"#
        let dryRun = #"\s*,\s*"--once"\s*,\s*"--dry-run"\s*,\s*"--json"\s*\]"#
        return try Regex(#"\["# + gap + #""(?:(?:"# + commands + #")"(?!\s*:)|config"(?!"# + configList + #")|auto"(?!"# + dryRun + "))")
    }

    private func failure(_ message: String) -> ReaderFailure {
        switch message {
        case let m where m.hasPrefix("unsupported cswap JSON schemaVersion "):
            let v = m.dropFirst("unsupported cswap JSON schemaVersion ".count).split(separator: ";").first.map(String.init) ?? ""
            return .unsupportedSchema(v)
        case let m where m.hasPrefix("cswap error: "):
            return .cswapError(String(m.dropFirst("cswap error: ".count)))
        default:
            return .cswapError(message)
        }
    }
}
