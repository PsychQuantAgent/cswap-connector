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

    @Test(arguments: [
        ("{\"schemaVersion\":2,\"accounts\":[]}", Int32(0), "unsupported cswap JSON schemaVersion 2; update cswap-connector"),
        ("{\"accounts\":[]}", Int32(0), "unsupported cswap JSON schemaVersion missing; update cswap-connector"),
        ("{\"schemaVersion\":\"2\",\"accounts\":[]}", Int32(0), "unsupported cswap JSON schemaVersion \"2\"; update cswap-connector"),
        ("{\"schemaVersion\":\"1\",\"accounts\":[]}", Int32(0), "unsupported cswap JSON schemaVersion \"1\"; update cswap-connector"),
        ("{\"schemaVersion\":2.5,\"accounts\":[]}", Int32(0), "unsupported cswap JSON schemaVersion 2.5; update cswap-connector"),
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

    @Test func `Dry-run with a non-integer schemaVersion is rejected`() {
        let line = #"{"schemaVersion":"2","event":"switch","trigger":"at-limit","to":{"number":2,"email":"b@example.com"}}"#
        let (r, _) = reader(auto: .result(0, line))
        #expect(r.switchPreview() == .failure(.unsupportedSchema("\"2\"")))
    }

    @Test(arguments: [("2.5", "2.5"), ("\"2\"", "\"2\"")])
    func `A dry run in an unsupported version is not read as no-switch`(version: String, shown: String) {
        let line = "{\"schemaVersion\":\(version),\"event\":\"no-switch\",\"reason\":\"below-threshold\"}"
        let (r, _) = reader(auto: .result(2, line))
        #expect(r.switchPreview() == .failure(.unsupportedSchema(shown)))
    }

    @Test func `cswap not found`() {
        let (r, _) = reader(list: .failure(.notFound))
        #expect(r.accounts() == .failure(.cswapNotFound))
        #expect(ReaderFailure.cswapNotFound.message == "cswap not found; install claude-swap to see account usage")
    }

    @Test func `Unsupported platform never runs cswap`() {
        let stub = StubRunner(["list": .result(0, Fixture.text("list_ok.json"))])
        let r = Reader(runner: stub, platformSupported: false)
        #expect(r.accounts() == .failure(.unsupportedPlatform))
        #expect(stub.calls.isEmpty)
        #expect(ReaderFailure.unsupportedPlatform.message == "unsupported platform")
    }

    @Test func `Timeout maps to the timeout message`() {
        let (r, _) = reader(list: .failure(.timedOut))
        #expect(r.accounts() == .failure(.timedOut))
        #expect(ReaderFailure.timedOut.message == "cswap did not answer within 5 s")
        // The message promises 5 s; the limit actually passed to the runner must match.
        #expect(Reader.timeout == 5)
    }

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

        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)!
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        #expect(files.contains { $0.lastPathComponent == Self.switchingFile })
        for file in files {
            #expect(try Self.violations(in: String(contentsOf: file, encoding: .utf8), file: file.lastPathComponent) == [])
        }
    }

    // spectra-scenario: cswap-reader / Switch invocation in another file
    @Test func `The guard catches a switch call in any other file`() throws {
        let call = #"try runner.run("cswap", ["switch", email, "--json"], timeout: 5)"#
        #expect(try Self.violations(in: call, file: Self.switchingFile) == [])
        for file in ["Reader.swift", "Tools.swift", "MCPServer.swift", "Hooks.swift", "SwitchAt.swift", "main.swift"] {
            #expect(try Self.violations(in: call, file: file).count == 1, "\(file)")
        }
    }

    @Test func `The switching file may do nothing but one switch`() throws {
        let call = #"["switch", email]"#
        #expect(try Self.violations(in: call + call, file: Self.switchingFile).count == 1)
        for other in [#"["run", email]"#, #"["config", "set"]"#, #"["--switch-to", email]"#, #"["switch", email, "--force"]"#] {
            #expect(try !Self.violations(in: other, file: Self.switchingFile).isEmpty, "\(other)")
        }
    }

    // spectra-scenario: switch-at / Hooks and MCP tools never switch / Only two files may switch
    @Test func `The guard keeps the switcher out of the hooks and the MCP server`() throws {
        let use = "AccountSwitcher().switchTo(email)"
        for file in ["Tools.swift", "MCPServer.swift", "Hooks.swift", "Reader.swift", "QueueTools.swift", "QueueAskHook.swift", "QueueCommand.swift", "main.swift"] {
            #expect(try Self.violations(in: use, file: file).count == 1, "\(file)")
        }
        #expect(try Self.violations(in: use, file: "SwitchAt.swift") == [])
        #expect(try Self.violations(in: use, file: "QueueSwitch.swift") == [])
        #expect(try Self.violations(in: "QueueAgent(dataRoot: root)", file: "Hooks.swift").count == 1)
        for call in ["queue.answer(email)", "queue.runStep()", "queue.step()", "queueSwitch().run(arguments)", "queue.register(options)"] {
            for file in ["MCPServer.swift", "QueueTools.swift", "QueueAskHook.swift", "Hooks.swift"] {
                #expect(try Self.violations(in: call, file: file).count == 1, "\(call) in \(file)")
            }
        }
    }

    /// The only file that may build a `cswap switch` argument list, and the files that may use its type.
    static let switchingFile = "AccountSwitcher.swift"
    static let agentUsers = ["QueueAgent.swift", "QueueSwitch.swift"]
    static let switcherUsers = [switchingFile, "SwitchAt.swift", "QueueSwitch.swift"]
    /// Hooks and tools show and ask. None of them may call what switches, or what makes a later switch possible without the user's request.
    static let neverSwitch = ["MCPServer.swift", "QueueTools.swift", "QueueAskHook.swift", "Hooks.swift", "Tools.swift"]

    /// What a source file does that could change cswap's state without being allowed to.
    static func violations(in text: String, file: String) throws -> [String] {
        var found: [String] = []
        // An argument list for any state-changing cswap subcommand, e.g. ["run", ...].
        let forbidden = try Regex(#"\[\s*"(run|add|remove|import|config|--switch-to)""#)
        if text.firstMatch(of: forbidden) != nil { found.append("\(file) builds a state-changing cswap argument list") }
        let switches = text.matches(of: try Regex(#"\[\s*"switch""#)).count
        if switches > (file == switchingFile ? 1 : 0) { found.append("\(file) builds a cswap switch argument list") }
        if text.contains("--force") { found.append("\(file) mentions --force") }
        if text.contains("QueueAgent("), !agentUsers.contains(file) { found.append("\(file) uses QueueAgent") }
        let carriesOut = try Regex(#"\.(answer|runStep|step|advance|register)\(|ueue(Switch\(\))?\.run\("#)
        if neverSwitch.contains(file), text.firstMatch(of: carriesOut) != nil { found.append("\(file) carries out a switch") }
        if text.contains("AccountSwitcher"), !switcherUsers.contains(file) { found.append("\(file) uses AccountSwitcher") }
        return found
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
