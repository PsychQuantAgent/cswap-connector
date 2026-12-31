import Foundation
import Testing
@testable import CswapCore

/// Claude cannot let the queue go on by itself: the user confirms it in a dialog of the client.
struct QueueConsentTests {
    let h = QueueHarness()

    func change(_ input: [String: Any], _ answer: DialogAnswer? = nil) -> ToolStep {
        QueueTools.change(h.subject, input: Data(jsonString(input).utf8), answer: answer)
    }

    /// What the dialog asks, or nil when the user is not asked.
    func asked(_ input: [String: Any]) -> Agreement? {
        if case .ask(let asked) = change(input) { asked } else { nil }
    }

    func question(_ input: [String: Any]) -> String? { asked(input)?.text }

    let goOn: [String: Any] = ["action": "rules", "goOnWithoutAnswer": true]

    @Test func `The dialog has the order, the account in use and the percentage, and nothing is stored yet`() throws {
        h.set()
        let before = h.queue
        let text = try #require(question(goOn))
        #expect(text.contains("without asking you") && text.contains("\nOrder: \(a) (in use), \(b), \(c)\n") && text.contains("at 98%?"))
        #expect(!text.contains("% left"), "a new reading must not make the answer invalid")
        #expect(h.queue == before && !h.agent.isRegistered)
        #expect(question(goOn.merging(["leaveAt": 100]) { $1 })?.contains("at the limit?") == true)
    }

    /// Claude Code shows three lines of a dialog and cuts each at the width of the window.
    @Test func `The dialog fits`() throws {
        for count in 2...6 {
            let emails = (0..<count).map { "account\($0)@example.com" }
            var queue = Queue(emails, inUse: emails[0], now: start)
            queue.rules.goOnWithoutAnswer = true
            for leaveAt in [98.0, 100] {
                queue.rules.leaveAt = leaveAt
                let lines = try #require(QueueText.agreement(from: nil, to: queue)).split(separator: "\n", omittingEmptySubsequences: false)
                #expect(lines.count == 3 && lines.allSatisfy { !$0.isEmpty } && lines[0].count <= 76)
                #expect(emails.allSatisfy { lines[1...].joined().contains($0) })
                #expect(lines.allSatisfy { $0.count <= 90 })
            }
        }
    }

    @Test func `Only a yes to this text stores it`() throws {
        h.set()
        let asked = try #require(asked(goOn))
        for answer in [DialogAnswer(.no, to: asked), DialogAnswer(.closed, to: asked), DialogAnswer(.yes, about: "something else")] {
            guard case .done(let output) = change(goOn, answer) else { Issue.record("asked again"); continue }
            #expect(output.texts[0].contains("nothing was changed"))
            #expect(h.queue?.rules.goOnWithoutAnswer == false && !h.agent.isRegistered)
        }
        guard case .done(let output) = change(goOn, DialogAnswer(.yes, to: asked)) else { return #expect(Bool(false)) }
        #expect(!output.isError && output.texts[0].contains("switches accounts without asking"))
        #expect(h.queue?.rules.goOnWithoutAnswer == true && h.agent.isRegistered)
    }

    // spectra-scenario: usage-mcp-tools / The queue changes while the dialog is open / Another order in between
    @Test func `Another order than the one in the dialog is not agreed to`() throws {
        h.set()
        let asked = try #require(asked(goOn))
        #expect(h.subject.change(.move(c, place: 2)).exit == .switched)
        guard case .done(let output) = change(goOn, DialogAnswer(.yes, to: asked)) else { return #expect(Bool(false)) }
        #expect(output.isError && output.texts[0].contains("while the dialog was open"))
        #expect(h.queue?.emails == [a, c, b] && h.queue?.rules.goOnWithoutAnswer == false)
    }

    @Test func `A new reading while the dialog is open does not matter`() throws {
        h.set()
        let asked = try #require(asked(goOn))
        h.used[a] = 61
        h.pass(minutes: 3)
        h.subject.note(h.list)
        guard case .done(let output) = change(goOn, DialogAnswer(.yes, to: asked)) else { return #expect(Bool(false)) }
        #expect(!output.isError && h.queue?.rules.goOnWithoutAnswer == true)
    }

    // spectra-scenario: usage-mcp-tools / A lower percentage / From 98 to 90
    @Test func `A lower percentage is asked about, a higher one is not`() {
        h.set { $0.rules.goOnWithoutAnswer = true }
        #expect(h.agent.register() == nil)
        #expect(question(["action": "rules", "leaveAt": 90])?.contains("90%") == true)
        #expect(question(["action": "rules", "leaveAt": 100]) == nil)
        #expect(h.queue?.rules.leaveAt == 100)
    }

    @Test func `Nothing else asks`() {
        h.set()
        #expect(question(["action": "rules", "leaveAt": 60]) == nil, "the queue waits, so nothing switches by itself")
        #expect(question(["action": "rules", "goOnWithoutAnswer": true, "dryRun": true]) == nil)
        h.set { $0.rules.goOnWithoutAnswer = true }
        #expect(h.agent.register() == nil)
        for input: [String: Any] in [goOn, ["action": "set", "accounts": [a, b, c]], ["action": "rules", "askAt": 70], ["action": "rules", "goOnWithoutAnswer": false]] {
            #expect(question(input) == nil, "\(input)")
        }
        #expect(h.queue?.rules.goOnWithoutAnswer == false)
    }

    /// The user's yes counts for these accounts in this order, and no longer once the queue has paused.
    func goingOn(_ keys: [String]? = nil, _ change: (inout Queue) -> Void = { _ in }) {
        h.set(keys) { $0.rules.goOnWithoutAnswer = true; change(&$0) }
        #expect(h.agent.register() == nil)
    }

    // spectra-scenario: usage-mcp-tools / A paused queue goes on / Resumed after a switch by hand
    @Test func `Resume asks after a switch by hand`() throws {
        goingOn()
        h.active = c
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused)
        let resume: [String: Any] = ["action": "resume"]
        let asked = try #require(asked(resume))
        #expect(asked.text.contains("\nOrder: \(a), \(b), \(c) (in use)\n") && h.queue?.state == .paused)
        guard case .done = change(resume, DialogAnswer(.no, to: asked)) else { return #expect(Bool(false)) }
        #expect(h.queue?.state == .paused)
        guard case .done(let output) = change(resume, DialogAnswer(.yes, to: asked)) else { return #expect(Bool(false)) }
        #expect(!output.isError && h.queue?.state == .running)
        #expect(QueueTools.cannotAsk(input: Data(jsonString(resume).utf8)).texts[0].contains("`queue resume`"))
    }

    // spectra-scenario: usage-mcp-tools / A paused queue goes on / Resumed after three switches
    @Test func `Resume asks after three switches`() {
        goingOn()
        for next in [b, c, a] {
            #expect(h.subject.answer(next).exit == .switched)
            h.pass(minutes: 4)
        }
        #expect(h.queue?.state == .paused)
        #expect(question(["action": "resume"]) != nil)
    }

    @Test func `Going on is agreed to while the queue is paused, and once more when it is resumed`() throws {
        h.set { $0.stop("x", start) }
        let asked = try #require(asked(goOn))
        guard case .done = change(goOn, DialogAnswer(.yes, to: asked)) else { return #expect(Bool(false)) }
        #expect(h.queue?.rules.goOnWithoutAnswer == true && h.queue?.state == .paused)
        #expect(question(["action": "move", "account": c, "position": 2]) == nil, "a paused queue switches nothing")
        #expect(question(["action": "resume"]) != nil)
    }

    // spectra-scenario: usage-mcp-tools / Other accounts or another order / Added, moved and set
    @Test func `A new account and a new order are asked about`() {
        h.shareOneEmail()
        h.keys.append(c)
        goingOn([aHome, b])
        #expect(question(["action": "add", "account": "3"])?.contains("\(a) (Team)") == true)
        #expect(question(["action": "set", "accounts": ["1", c]])?.contains(c) == true)
        #expect(question(["action": "set", "accounts": [b, "1"]]) != nil)
        #expect(h.queue?.emails == [aHome, b])

        let h2 = QueueConsentTests()
        h2.goingOn()
        #expect(h2.question(["action": "move", "account": c, "position": 2]) != nil)
        #expect(h2.h.queue?.emails == [a, b, c])
    }

    // spectra-scenario: usage-mcp-tools / Other accounts or another order / No longer once round
    @Test func `Going round again and again is more than once`() {
        var once = Queue([a, b], inUse: a, now: start)
        once.once = true
        once.rules.goOnWithoutAnswer = true
        var always = once
        always.once = false
        #expect(QueueText.agreement(from: once, to: always) != nil)
        #expect(QueueText.agreement(from: always, to: once) == nil && QueueText.agreement(from: once, to: once) == nil)
    }

    // spectra-scenario: usage-mcp-tools / Less than was agreed to / Removed, raised and paused
    @Test func `Less than was agreed to is not asked about`() {
        goingOn()
        for input: [String: Any] in [["action": "remove", "account": b], ["action": "rules", "leaveAt": 99.5], ["action": "pause"]] {
            #expect(question(input) == nil, "\(input)")
        }
        #expect(h.queue?.emails == [a, c] && h.queue?.rules.leaveAt == 99.5 && h.queue?.state == .paused)
    }

    /// The queue moves an account to its end after a reset. That lies before the change, so it is no new order.
    @Test func `An order that the queue made itself is no change`() {
        h.resets[b] = start + 3600 * 2
        goingOn([a, b, c])
        h.pass(minutes: 180)
        h.resets[b] = start + 7200 + 7 * 86400
        #expect(question(["action": "rules", "leaveAt": 99.5]) == nil)
        #expect(h.queue?.emails == [a, c, b])
    }

    @Test func `The command for each change`() {
        #expect(QueueChange.add("a@example.com (Team)", place: 2).command == "queue add 'a@example.com (Team)' --at 2")
        #expect(QueueChange.set([a, "3"], once: true).command == "queue set \(a) 3 --once" && QueueChange.move("3", place: 1).command == "queue move 3 1")
        #expect(QueueChange.remove(b).command == "queue remove \(b)" && QueueChange.pause.command == "queue pause")
    }

    @Test func `The command asks nothing`() {
        h.set()
        #expect(h.subject.run(["rules", "--go-on"]).exit == .switched)
        #expect(h.queue?.rules.goOnWithoutAnswer == true)
    }
}

/// The same with the built server and both kinds of client.
@Suite(.serialized)
struct QueueDialogTests {
    enum Kind: CaseIterable { case older, newer }
    enum Reply { case action(String), error }

    let server = MCPTests()
    let active: String, other: String
    static let label = "com.example.dialog-test"

    init() throws {
        try server.installFakeCswap()
        let known = accounts(Fixture.text("list_ok.json"))
        active = try #require(known.first { $0.active == true }?.email)
        other = try #require(known.first { $0.active != true }?.email)
        // The file is there already, so the server does not call the real launchctl.
        let agents = server.dir.appendingPathComponent("Library/LaunchAgents")
        try FileManager.default.createDirectory(at: agents, withIntermediateDirectories: true)
        try Data().write(to: agents.appendingPathComponent("\(Self.label).queue.plist"))
        let set = try server.texts(server.exchange([server.call(1, "cswap_queue_change", ["action": "set", "accounts": [active, other]])])[1])
        try #require(!set.isError, "\(set.texts)")
    }

    var goesOn: Bool? { QueueStore(folder: server.dir.appendingPathComponent(".claude/.cswap")).queue?.rules.goOnWithoutAnswer }

    /// One call of the change tool. `reply` nil: the client did not say that it can ask the user.
    func goOn(_ kind: Kind, _ reply: Reply?, _ more: [String: Any] = [:], after seconds: TimeInterval = 0, valid: TimeInterval? = nil) throws -> (output: (texts: [String], isError: Bool), dialog: String?) {
        let client = try DialogClient(server, label: Self.label, newer: kind == .newer, asks: reply != nil, valid: valid)
        client.wait = seconds
        defer { client.end() }
        let arguments = ["action": "rules", "goOnWithoutAnswer": true].merging(more) { $1 }
        return try client.call("cswap_queue_change", arguments, reply)
    }

    // spectra-scenario: usage-mcp-tools / The user says yes / Accepted by both kinds of client
    @Test(arguments: Kind.allCases)
    func `After a yes the queue goes on`(kind: Kind) throws {
        let (output, dialog) = try goOn(kind, .action("accept"))
        #expect(!output.isError && output.texts[0].contains("switches accounts without asking"), "\(output.texts)")
        let text = try #require(dialog)
        #expect(text.contains("Order: \(active) (in use), \(other)\n") && text.contains("98%"))
        #expect(goesOn == true)
    }

    // spectra-scenario: usage-mcp-tools / The user says no / Declined and closed
    @Test(arguments: Kind.allCases, ["decline", "cancel"])
    func `After a no nothing is changed`(kind: Kind, action: String) throws {
        let (output, dialog) = try goOn(kind, .action(action))
        #expect(dialog != nil && output.texts[0].contains(action == "decline" ? "The user did not agree, so nothing was changed" : "closed without an answer, so nothing was changed"))
        #expect(goesOn == false)
    }

    // spectra-scenario: usage-mcp-tools / The client has no dialog / The command is named
    @Test(arguments: Kind.allCases)
    func `Without a dialog the command is named`(kind: Kind) throws {
        let (output, dialog) = try goOn(kind, nil, ["leaveAt": 95])
        #expect(dialog == nil && output.isError && output.texts[0].contains("`queue rules --go-on --leave-at 95`"), "\(output.texts)")
        #expect(goesOn == false)
    }

    // spectra-scenario: usage-mcp-tools / The yes comes late / With both kinds of client
    @Test(arguments: Kind.allCases)
    func `A late yes changes nothing and says why`(kind: Kind) throws {
        let (output, _) = try goOn(kind, .action("accept"), after: 2.5, valid: 1)
        #expect(output.isError && output.texts[0].contains("nothing was changed, because the answer came more than one hour after the question"), "\(output.texts)")
        #expect(goesOn == false)
        #expect(try !goOn(kind, .action("accept"), after: 2.5, valid: 9000).output.isError)
    }

    @Test func `A dialog that fails changes nothing`() throws {
        let (output, _) = try goOn(.older, .error)
        #expect(output.isError && output.texts[0].contains("`queue rules --go-on`"))
        #expect(goesOn == false)
    }
}

/// A client of the server that can answer its dialogs.
final class DialogClient {
    private let process = Process()
    private let input = Pipe(), output = Pipe()
    private var rest = Data()
    private let newer: Bool, capabilities: [String: Any]
    private var id = 0
    /// How long the user takes.
    var wait: TimeInterval = 0

    /// `valid`: for how many seconds the server takes an answer.
    init(_ server: MCPTests, label: String, newer: Bool, asks: Bool, valid: TimeInterval? = nil) throws {
        self.newer = newer
        capabilities = asks ? ["elicitation": ["form": [:] as [String: Any]]] : [:]
        process.executableURL = MCPTests.binary
        process.arguments = ["mcp"]
        process.environment = ["PATH": "\(server.dir.path):/usr/bin:/bin", "HOME": server.dir.path, QueueAgent.labelVariable: label]
        process.environment!["CSWAP_CONNECTOR_ANSWER_SECONDS"] = valid.map { String($0) }
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        guard !newer else { return }
        _ = try request("initialize", ["protocolVersion": "2025-06-18", "capabilities": capabilities, "clientInfo": ["name": "test", "version": "1"]])
        try send(["jsonrpc": "2.0", "method": "notifications/initialized"])
    }

    func end() { process.terminate(); process.waitUntilExit() }

    func call(_ name: String, _ arguments: [String: Any], _ reply: QueueDialogTests.Reply?) throws -> (output: (texts: [String], isError: Bool), dialog: String?) {
        var parameters: [String: Any] = ["name": name, "arguments": arguments]
        var dialog: String?
        while true {
            let message = try request("tools/call", parameters) { request in
                dialog = (request["params"] as? [String: Any])?["message"] as? String
                Thread.sleep(forTimeInterval: wait)
                switch reply {
                case .action(let action)?: return ["result": ["action": action, "content": [:] as [String: Any]]]
                case .error?, nil: return ["error": ["code": -32603, "message": "no dialog"]]
                }
            }
            let result = try #require(message["result"] as? [String: Any], "\(message)")
            guard result["resultType"] as? String == "input_required" else {
                let texts = (result["content"] as? [[String: Any]])?.compactMap { $0["text"] as? String } ?? []
                return ((texts, result["isError"] as? Bool ?? false), dialog)
            }
            let (key, asked) = try #require((result["inputRequests"] as? [String: [String: Any]])?.first)
            dialog = (asked["params"] as? [String: Any])?["message"] as? String
            guard case .action(let action)? = reply else { throw CommandFailure.timedOut }
            Thread.sleep(forTimeInterval: wait)
            parameters["inputResponses"] = [key: ["action": action, "content": [:] as [String: Any]]]
            parameters["requestState"] = result["requestState"]
        }
    }

    /// Answers what the server asks meanwhile.
    private func request(_ method: String, _ parameters: [String: Any], onRequest: ([String: Any]) -> [String: Any] = { _ in [:] }) throws -> [String: Any] {
        id += 1
        var parameters = parameters
        if newer {
            parameters["_meta"] = ["io.modelcontextprotocol/protocolVersion": "2026-07-28", "io.modelcontextprotocol/clientCapabilities": capabilities,
                                   "io.modelcontextprotocol/clientInfo": ["name": "test", "version": "1"]] as [String: Any]
        }
        try send(["jsonrpc": "2.0", "id": id, "method": method, "params": parameters])
        while true {
            let message = try next()
            if message["method"] == nil, message["id"] as? Int == id { return message }
            if message["method"] != nil, let asked = message["id"] {
                try send(["jsonrpc": "2.0", "id": asked].merging(onRequest(message)) { $1 })
            }
        }
    }

    private func send(_ message: [String: Any]) throws {
        try input.fileHandleForWriting.write(contentsOf: JSONSerialization.data(withJSONObject: message) + Data("\n".utf8))
    }

    private func next() throws -> [String: Any] {
        while true {
            if let end = rest.firstIndex(of: 0x0A) {
                let line = rest[..<end]
                rest = Data(rest[(end + 1)...])
                if let message = try JSONSerialization.jsonObject(with: line) as? [String: Any] { return message }
                continue
            }
            var ready = pollfd(fd: output.fileHandleForReading.fileDescriptor, events: Int16(POLLIN), revents: 0)
            guard poll(&ready, 1, 20_000) == 1 else { throw CommandFailure.timedOut }
            let data = output.fileHandleForReading.availableData
            guard !data.isEmpty else { throw CommandFailure.timedOut }
            rest += data
        }
    }
}
