import Foundation
import Testing
@testable import CswapCore

/// Drives the built `cswap-connector mcp` binary over stdio, with a fake `cswap` on PATH.
@Suite(.serialized)
final class MCPTests {
    let dir = programFolder()

    /// `make test-universal` names the program that is released.
    static var binary: URL {
        if let other = ProcessInfo.processInfo.environment["CSWAP_TEST_PROGRAM"] { return URL(fileURLWithPath: other) }
        return URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent(".build/debug/cswap-connector")
    }

    var callLog: URL { dir.appendingPathComponent("calls.log") }

    /// Writes a fake cswap that prints `list` / `auto` fixtures and appends
    /// every invocation to `callLog`; the overrides replace a fixture's output.
    func installFakeCswap(listOverride: String? = nil, autoFixture: String = "dryrun_switch.jsonl", autoOverride: String? = nil, autoExit: Int = 0) throws {
        let list = dir.appendingPathComponent("list.json")
        try (listOverride ?? Fixture.text("list_ok.json")).write(to: list, atomically: true, encoding: .utf8)
        let auto = dir.appendingPathComponent("auto.jsonl")
        try (autoOverride ?? Fixture.text(autoFixture)).write(to: auto, atomically: true, encoding: .utf8)
        let script = dir.appendingPathComponent("cswap")
        try """
        #!/bin/sh
        echo "$*" >> "\(callLog.path)"
        case "$1" in
          list) cat "\(list.path)" ;;
          auto) cat "\(auto.path)"; exit \(autoExit) ;;
          *) echo "unexpected cswap call: $*" >&2; exit 99 ;;
        esac
        """.write(to: script, atomically: true, encoding: .utf8)
        // Never the real launchctl: it has the job of the user's own queue.
        let launchctl = dir.appendingPathComponent("launchctl")
        try "#!/bin/sh\ncase \"$1\" in print) exit 113 ;; esac\n".write(to: launchctl, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: launchctl.path)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script.path)
    }

    /// Sends JSON-RPC lines and returns the responses keyed by id.
    func exchange(_ requests: [[String: Any]]) throws -> [Int: [String: Any]] {
        let process = Process()
        process.executableURL = Self.binary
        process.arguments = ["mcp"]
        process.environment = ["PATH": "\(dir.path):/usr/bin:/bin", "HOME": dir.path]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        defer { process.terminate() }

        let initialize: [String: Any] = [
            "jsonrpc": "2.0", "id": 0, "method": "initialize",
            "params": ["protocolVersion": "2025-06-18", "capabilities": [:] as [String: Any], "clientInfo": ["name": "test", "version": "1"]],
        ]
        let initialized: [String: Any] = ["jsonrpc": "2.0", "method": "notifications/initialized"]

        // Collect stdout as it arrives, then wait until every request id has an answer.
        let collected = OutputCollector()
        output.fileHandleForReading.readabilityHandler = { handle in
            collected.append(handle.availableData)
        }
        func parsed() -> [Int: [String: Any]] {
            var responses: [Int: [String: Any]] = [:]
            for line in String(decoding: collected.get(), as: UTF8.self).split(separator: "\n") {
                if let object = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any],
                   let id = object["id"] as? Int {
                    responses[id] = object
                }
            }
            return responses
        }
        func send(_ message: [String: Any]) throws {
            var data = try JSONSerialization.data(withJSONObject: message)
            data.append(0x0A)
            input.fileHandleForWriting.write(data)
        }
        func waitFor(_ ids: Set<Int>) throws {
            let deadline = Date().addingTimeInterval(30)
            while !ids.isSubset(of: Set(parsed().keys)) && Date() < deadline { Thread.sleep(forTimeInterval: 0.02) }
            // The next request would not show that the server survived this one.
            try #require(ids.isSubset(of: Set(parsed().keys)), "no reply to \(ids) within 30 seconds")
        }

        try send(initialize)
        try waitFor([0])
        try send(initialized)
        // One at a time, so a later request shows that the server survived the earlier answer.
        for request in requests {
            try send(request)
            try waitFor(Set([request["id"] as? Int].compactMap { $0 }))
        }
        output.fileHandleForReading.readabilityHandler = nil
        try input.fileHandleForWriting.close()
        process.terminate()
        process.waitUntilExit()
        let responses = parsed()
        return responses
    }

    func call(_ id: Int, _ name: String, _ arguments: [String: Any] = [:]) -> [String: Any] {
        ["jsonrpc": "2.0", "id": id, "method": "tools/call", "params": ["name": name, "arguments": arguments]]
    }

    func texts(_ response: [String: Any]?) throws -> (texts: [String], isError: Bool) {
        let result = try #require(response?["result"] as? [String: Any])
        let content = try #require(result["content"] as? [[String: Any]])
        #expect(content.allSatisfy { $0["type"] as? String == "text" })
        return (try content.map { try #require($0["text"] as? String) }, (result["isError"] as? Bool) ?? false)
    }

    // spec-example: usage-mcp-tools / three accounts through cswap_usage
    @Test func `Usage tool returns the block and a JSON array`() throws {
        try installFakeCswap()
        let (out, isError) = try texts(exchange([call(1, "cswap_usage")])[1])
        #expect(!isError)
        #expect(out.count == 2)
        #expect(out.first?.hasPrefix("cswap accounts") == true)
        let array = try #require(JSONSerialization.jsonObject(with: Data(out[1].utf8)) as? [[String: Any]])
        #expect(array.count == 3)
    }

    @Test func `Schema mismatch is a tool error and the server keeps answering`() throws {
        try installFakeCswap(listOverride: #"{"schemaVersion":2,"accounts":[]}"#)
        let responses = try exchange([call(1, "cswap_usage"), ["jsonrpc": "2.0", "id": 2, "method": "tools/list"]])
        let (out, isError) = try texts(responses[1])
        #expect(isError)
        #expect(out == ["cswap-connector: unsupported cswap JSON schemaVersion 2; update cswap-connector"])
        #expect(responses[2]?["result"] != nil)
    }

    // spectra-scenario: usage-mcp-tools / Preview proposes without switching / The commands have the number
    @Test func `Switch preview proposes without switching`() throws {
        try installFakeCswap()
        let (out, isError) = try texts(exchange([call(1, "cswap_switch_preview")])[1])
        #expect(!isError)
        let text = try #require(out.first)
        #expect(text.hasPrefix("switch\n"))
        #expect(text.contains("account 2 (b@example.com)"))
        #expect(text.contains("cswap switch 2"))
        #expect(text.contains("cswap run 2"))
        #expect(text.hasSuffix("Switching happens only after the user agrees."))
        // The dry run, and the list for the plans: nothing that could switch accounts.
        let calls = try String(contentsOf: callLog, encoding: .utf8).split(separator: "\n").map(String.init)
        #expect(calls == [Reader.dryRunArguments.joined(separator: " "), "list --json"])
    }

    @Test func `Preview failure is a tool error`() throws {
        try installFakeCswap(autoOverride: #"{"schemaVersion":1,"error":{"message":"lock busy"}}"#, autoExit: 1)
        let (out, isError) = try texts(exchange([call(1, "cswap_switch_preview")])[1])
        #expect(isError)
        #expect(out == ["cswap-connector: cswap error: lock busy"])
    }

    @Test(arguments: [("dryrun_noswitch.jsonl", 2, "no-switch"), ("dryrun_blocked.jsonl", 3, "blocked")])
    func `Preview reports no-switch and blocked`(fixture: String, code: Int, prefix: String) throws {
        try installFakeCswap(autoFixture: fixture, autoExit: code)
        let (out, isError) = try texts(exchange([call(1, "cswap_switch_preview")])[1])
        #expect(!isError)
        #expect(out.first?.hasPrefix(prefix) == true)
    }
}
