import Foundation
import Testing
@testable import CswapCore

/// The MCP tools for the queue.
struct QueueToolsTests {
    let h = QueueHarness()

    func change(_ input: [String: Any]) -> (text: String, isError: Bool) {
        guard case .done(let output) = QueueTools.change(h.subject, input: Data(jsonString(input).utf8)) else {
            Issue.record("asked the user: \(input)")
            return ("", true)
        }
        return (output.texts.joined(), output.isError)
    }

    // spectra-scenario: usage-mcp-tools / The queue is looked at / Text first, then JSON
    @Test func `The queue comes as text and then as JSON`() throws {
        h.set([a, b])
        let output = QueueTools.show(h.subject)
        #expect(output.texts.count == 2 && !output.isError)
        #expect(output.texts[0].contains(a) && output.texts[0].contains("\nNext      2 \(b)   ████████░░░░░░░░░░░┊  40%"))
        let json = try #require(JSONSerialization.jsonObject(with: Data(output.texts[1].utf8)) as? [String: Any])
        #expect((json["accounts"] as? [[String: Any]])?.compactMap { $0["account"] as? String } == [a, b])
        #expect(json["next"] as? String == b && json["defaultLimit"] as? Double == 98 && json["rules"] == nil)
    }

    @Test func `Neither a missing queue nor a silent cswap is an error`() throws {
        #expect(!QueueTools.show(h.subject).isError)
        h.set([a, b])
        h.pass(minutes: 6)
        h.readable = false
        let output = QueueTools.show(h.subject)
        #expect(!output.isError && output.texts[0].contains("cannot be read now"))
        let json = try JSONSerialization.jsonObject(with: Data(output.texts[1].utf8)) as? [String: Any]
        #expect(json?["usageReadAt"] as? String == SwitchAt.timestamp(start - 600) && (json?["usageNotNewerBecause"] as? String)?.contains("cswap did not answer") == true)
        #expect((json?["accounts"] as? [[String: Any]])?.first?["used7d"] as? Double == 50)
    }

    // spectra-scenario: usage-mcp-tools / An account is moved / Moved to the second place
    @Test func `An account is moved, and nothing is switched`() throws {
        h.set { $0.stop("x", start) }
        let (text, isError) = change(["action": "move", "account": c, "position": 2])
        #expect(!isError)
        let halves = text.components(separatedBy: "After:")
        #expect(halves.count == 2 && halves[0].contains("3rd       3 \(c)") && halves[1].contains("Next      3 \(c)") && halves[1].contains("3rd       2 \(b)"))
        #expect(h.queue?.emails == [a, c, b] && h.switches.isEmpty)
    }

    // spectra-scenario: usage-mcp-tools / Wrong input / Move without a position
    @Test func `A missing parameter is named and nothing is stored`() {
        h.set([a, b])
        let (text, isError) = change(["action": "move", "account": b])
        #expect(isError && text.contains("position"))
        #expect(h.queue?.emails == [a, b])
    }

    // spectra-scenario: usage-mcp-tools / A reminder / A reminder without a time
    @Test func `Input that does not fit is refused`() {
        h.set([a, b])
        let before = h.queue
        let wrong: [([String: Any], String)] = [
            ([:], "action must be one of"), (["action": "switch", "account": b], "action must be one of"), (["action": "pause", "account": b], "account does not belong to"),
            (["action": "pause", "dryRun": true], "dryRun does not belong"), (["action": "set"], "accounts"), (["action": "set", "accounts": a], "a list"),
            (["action": "add"], "account"), (["action": "move", "account": b, "position": "1"], "whole number"), (["action": "move", "account": b, "position": true], "whole number"),
            (["action": "defaultLimit", "limitAt": true], "a number"), (["action": "defaultLimit"], "limitAt"), (["action": "defaultLimit", "limitAt": 10], "from 40 to 99.9"),
            (["action": "set", "accounts": [a, b], "goOnWithoutAnswer": true], "does not belong"),
            (["action": "remind"], "account"), (["action": "remind", "account": a], "say when to remind"), (["action": "remind", "account": a, "remindAt": [] as [Double]], "say when to remind"),
            (["action": "remind", "account": a, "remindAt": [0]], "1 to 99.9"), (["action": "remind", "account": a, "remindAt": 80], "a list of numbers"), (["action": "remind", "account": a, "remindAt": [true]], "a list of numbers"),
            (["action": "remind", "account": a, "remindAt": [80], "noReminder": true], "either"), (["action": "remind", "account": a, "remindBeforeReset": 1], "true or false"),
            (["action": "stop", "force": true], "force does not belong"),
        ]
        for (input, error) in wrong {
            let (text, isError) = change(input)
            #expect(isError && text.contains(error) && !text.contains("\n"), "\(input): \(text)")
        }
        guard case .done(let output) = QueueTools.change(h.subject, input: Data("[]".utf8)) else { return #expect(Bool(false)) }
        #expect(output.isError)
        #expect(h.queue == before)
    }

    // spectra-scenario: usage-mcp-tools / The queue switches by itself / What is gone
    @Test func `The old rules name what takes their place`() {
        h.set([a, b])
        let before = h.queue
        for old in ["goOnWithoutAnswer": true, "askAt": 70, "leaveAt": 95] as [String: Any] {
            let (text, isError) = change(["action": "rules", old.key: old.value])
            #expect(isError && text.contains("defaultLimit") && text.contains("remind"), "\(text)")
        }
        #expect(h.queue == before)
    }

    // spectra-scenario: usage-mcp-tools / The queue switches by itself / Said in plain words
    @Test func `That it switches by itself is said in plain words`() {
        let (text, isError) = change(["action": "set", "accounts": [a, b], "dryRun": true])
        #expect(!isError && text.contains("switches accounts by itself, at 98%") && text.contains("nothing is stored"))
        #expect(h.queue == nil && !h.agent.isRegistered)
    }

    @Test func `Every action works`() {
        h.set([a, b]) { $0.stop("x", start) }
        #expect(!change(["action": "set", "accounts": [a, b]]).isError)
        #expect(!change(["action": "add", "account": c]).isError)
        #expect(!change(["action": "remove", "account": b]).isError)
        #expect(!change(["action": "defaultLimit", "limitAt": 100]).isError && !change(["action": "remind", "account": a, "remindAt": [75], "remindBeforeReset": true]).isError)
        #expect(h.queue?.emails == [a, c] && h.queue?.limits.of(AccountID(a))?.reminder == AccountReminder(at: [75], beforeReset: true) && h.queue?.rules.leaveAt == 100)
        #expect(!change(["action": "pause"]).isError)
        #expect(!change(["action": "stop"]).isError)
        #expect(h.store.read() == .none && h.switches.isEmpty)
    }

    // MARK: - The server

    // spectra-scenario: usage-mcp-tools / A limit, a skip and the way back / All three
    @Test func `A limit, a skip and undo switch nothing`() {
        h.set { $0.stop("x", start) }
        #expect(!change(["action": "limit", "account": b, "limitAt": 85, "lastDayAt": 95]).isError)
        #expect(h.queue?.limits.of(AccountID(b))?.always == AccountLimit(85, lastDay: 95))
        let (text, isError) = change(["action": "skip", "account": c])
        #expect(!isError && text.components(separatedBy: "After:").last?.contains("skipped, back ") == true)
        #expect(!change(["action": "undo"]).isError)
        #expect(h.queue?.limits.of(AccountID(c)) == nil && h.queue?.limits.of(AccountID(b)) != nil && h.switches.isEmpty)
    }

    // spectra-scenario: usage-mcp-tools / A limit, a skip and the way back / A limit without a number
    @Test func `A limit needs a percentage or its removal`() {
        h.set([a, b])
        for input in [["action": "limit", "account": b], ["action": "limit", "account": b, "limitAt": 85, "noLimit": true],
                      ["action": "limit", "account": b, "noLimit": true, "lastDayAt": 90], ["action": "limit", "account": b, "noLimit": false]] as [[String: Any]] {
            let (text, isError) = change(input)
            #expect(isError && text.contains("limitAt"))
        }
        #expect(change(["action": "skip", "account": b, "limitAt": 80]).text.contains("limitAt does not belong to the action skip"))
        #expect(h.queue?.limits.isEmpty == true)
    }

    // spectra-scenario: usage-mcp-tools / The list of tools / Five tools and their hints
    @Test func `The server has five tools, and one of them changes something`() throws {
        let server = MCPTests()
        try server.installFakeCswap()
        let responses = try server.exchange([["jsonrpc": "2.0", "id": 1, "method": "tools/list"]])
        let tools = try #require((responses[1]?["result"] as? [String: Any])?["tools"] as? [[String: Any]])
        let readOnly = Dictionary(uniqueKeysWithValues: tools.map { ($0["name"] as? String ?? "", ($0["annotations"] as? [String: Any])?["readOnlyHint"] as? Bool) })
        #expect(readOnly == ["cswap_usage": true, "cswap_switch_preview": true, "cswap_settings": true, "cswap_queue": true, "cswap_queue_change": false])
        let needInput = tools.filter { ($0["inputSchema"] as? [String: Any])?["required"] as? [String] ?? [] != [] }
        #expect(needInput.compactMap { $0["name"] as? String } == ["cswap_queue_change"])
        // For the others an empty object is enough, and nothing else in the schema forbids it.
        for tool in tools where readOnly[tool["name"] as? String ?? ""] == true {
            let schema = try #require(tool["inputSchema"] as? [String: Any])
            #expect(schema["type"] as? String == "object" && Set(schema.keys).isSubset(of: ["type", "properties", "required", "additionalProperties", "$schema"]), "\(schema)")
        }
        let schema = try #require(tools.first { $0["name"] as? String == "cswap_queue_change" }?["inputSchema"] as? [String: Any])
        let properties = try #require(schema["properties"] as? [String: [String: Any]])
        #expect(properties["remindAt"] != nil && properties["goOnWithoutAnswer"] == nil && properties["askAt"] == nil && properties["leaveAt"] == nil)
        #expect(!FileManager.default.fileExists(atPath: server.callLog.path), "the start must not wait for cswap")
        #expect((tools.first { $0["name"] as? String == "cswap_queue_change" }?["annotations"] as? [String: Any])?["idempotentHint"] as? Bool == false)
    }

    @Test func `The server sets and shows a queue and never switches`() throws {
        let server = MCPTests()
        try server.installFakeCswap()
        let known = accounts(Fixture.text("list_ok.json"))
        let active = try #require(known.first { $0.active == true }?.email), other = try #require(known.first { $0.active != true }?.email)
        // The file is there already, so the server does not call the real launchctl.
        let agents = server.dir.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try Data().write(to: agents.appendingPathComponent("com.example.tools-test.queue.plist"))
        let client = try DialogClient(server, label: "com.example.tools-test", newer: true, asks: true)
        defer { client.end() }
        let set = try client.call("cswap_queue_change", ["action": "set", "accounts": [active, other]], .action("accept")).output
        #expect(!set.isError, "\(set.texts)")
        let shown = try server.texts(server.exchange([server.call(1, "cswap_queue")])[1])
        #expect(shown.texts.count == 2 && shown.texts[0].contains(other))
        #expect(FileManager.default.fileExists(atPath: server.dir.appendingPathComponent(".claude/.cswap/queue.json").path))
        #expect(try !String(contentsOf: server.callLog, encoding: .utf8).contains("switch"))
    }
}
