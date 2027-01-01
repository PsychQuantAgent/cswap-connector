import Foundation
import Testing
@testable import CswapCore

/// The question at a break, and what Claude is told about the queue.
struct QueueHookTests {
    let h = QueueHarness()

    func due() {
        h.used[a] = 81
        h.set()
    }

    // MARK: - At a break

    // spectra-scenario: account-queue / A task is running / No break without two empty lists
    @Test func `Without two empty lists there is no break, and cswap is not read`() throws {
        due()
        let inputs = [#""background_tasks":[{"id":"x"}],"session_crons":[]"#, #""background_tasks":[],"session_crons":[{"id":"x"}]"#, #""background_tasks":[]"#,
                      #""session_crons":[]"#, #""background_tasks":null,"session_crons":[]"#, #""background_tasks":[],"session_crons":[],"agent_id":"sub""#]
        for input in inputs {
            #expect(h.breakLine(input: HookInput.read(from: Data(#"{"session_id":"s1",\#(input)}"#.utf8))) == nil, "\(input)")
        }
        #expect(h.reads == 0)
        #expect(h.breakLine(input: HookInput.read(from: Data(#"{"session_id":"s1","background_tasks":[],"session_crons":[]}"#.utf8))) != nil)
    }

    // spectra-scenario: account-queue / Two sessions at the same moment / Eight hooks and one question
    @Test func `Of eight hooks at the same time, one asks`() {
        due()
        let lock = NSLock()
        nonisolated(unsafe) var lines: [String] = []
        DispatchQueue.concurrentPerform(iterations: 8) { number in
            if let line = h.breakLine("s\(number)") { lock.withLock { lines.append(line) } }
        }
        #expect(lines.count == 1)
        #expect(h.switches.isEmpty)
    }

    // spectra-scenario: account-queue / A question is shown / The line at 81 percent
    @Test func `The line names the reason, the next account and the other sessions`() throws {
        due()
        h.agents = #"[{"sessionId":"s1","status":"busy"},{"sessionId":"s2","status":"busy"},{"sessionId":"s3","status":"busy"},{"sessionId":"s4","status":"idle"}]"#
        let line = try #require(h.breakLine())
        #expect(line.hasPrefix("cswap queue: \(a) has used 81% of its week"))
        #expect(line.contains("Next is \(b) with 60% left, which expires \(QueueText.time(resetOf[b]!, now: start))."))
        #expect(line.contains("2 other sessions are working."))
        #expect(line.hasSuffix("Switch now? Without an answer the account stays."))
        #expect(!line.contains("\n"))
    }

    // spectra-scenario: account-queue / A question is shown / The number of sessions is unknown
    @Test func `When the sessions cannot be counted the line says so`() {
        due()
        h.agents = nil
        #expect(h.breakLine()?.contains("It is not known how many other sessions are working.") == true)
    }

    @Test func `cswap is read at most every ten minutes`() {
        h.set()
        #expect(h.breakLine() == nil && h.reads == 1)
        h.pass(minutes: 9)
        #expect(h.breakLine() == nil && h.reads == 1)
        h.pass(minutes: 1.1)
        h.used[a] = 81
        #expect(h.breakLine() != nil && h.reads == 2)
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil && h.reads == 3)
    }

    // spectra-scenario: account-queue / Nothing is due / A question that another read made due
    @Test func `A question that is due already needs no other read`() {
        h.set()
        h.used[a] = 81
        h.subject.note(h.list)
        h.readable = false
        #expect(h.breakLine()?.contains("has used 81% of its week") == true)
        #expect(h.reads == 0)
        h.readable = true
        h.used[a] = 95
        // 95% is 14 points away then.
        h.pass(minutes: 1.9)
        #expect(h.breakLine() == nil && h.reads == 0)
        h.pass(minutes: 0.1)
        #expect(h.breakLine()?.contains("has used 95% of its week") == true)
        #expect(h.reads == 1)
    }

    @Test func `A failed read is tried again after ten minutes and says nothing`() {
        due()
        h.readable = false
        #expect(h.breakLine() == nil)
        #expect(h.breakLine() == nil && h.reads == 1)
        h.readable = true
        h.pass(minutes: 11)
        #expect(h.breakLine() != nil)
    }

    @Test func `Answers that nobody reads use up no question`() {
        due()
        #expect(h.hook(isScript: true).handle(HookInput(sessionID: "s1", error: nil, backgroundTasks: 0, sessionCrons: 0)).isEmpty)
        #expect(h.reads == 0)
        #expect(h.breakLine() != nil)
    }

    // spectra-scenario: account-queue / Switched by hand / Paused and told once
    @Test func `A switch by hand is told once, and nothing is switched back`() {
        h.set()
        h.active = c
        #expect(h.breakLine() == "cswap queue: the queue is paused: the account in use was changed by hand, from \(a) to \(c). Say `resume` to go on with the account in use now.")
        h.pass(minutes: 20)
        #expect(h.breakLine() == nil)
        #expect(h.switches.isEmpty && h.active == c)
    }

    @Test func `A new order is told at once and only once`() {
        h.set()
        h.resets[c] = start + 86400
        #expect(h.breakLine()?.contains("the weekly resets have changed") == true)
        #expect(h.breakLine()?.contains("has 80% left, which expires") == true)
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil)
    }

    // MARK: - The wrapper

    // spectra-scenario: account-queue / Nothing is due / No program on the path
    @Test(arguments: ["next-look", "next-look-2"])
    func `Without a queue or before its time, the wrapper starts nothing`(file: String) throws {
        let home = temporaryDirectory(), folder = home.appendingPathComponent(".claude/.cswap"), next = folder.appendingPathComponent(file)
        func run(path: String) throws -> (code: Int32, out: String) {
            let process = Process(), out = Pipe()
            process.executableURL = WrapperTests.plugin.appendingPathComponent("bin/cswap-connector-wrapper.sh")
            process.arguments = ["queue-ask"]
            // The plugin's program says so when it is started.
            process.environment = ["PATH": path, "HOME": home.path, "CSWAP_CONNECTOR_BIN": "/bin/echo", "CLAUDE_PLUGIN_DATA": home.path]
            process.standardInput = FileHandle.nullDevice
            process.standardOutput = out
            process.standardError = out
            try process.run()
            let data = out.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return (process.terminationStatus, String(decoding: data, as: UTF8.self))
        }
        #expect(try run(path: "/nonexistent") == (0, ""))
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        #expect(try run(path: "/nonexistent") == (0, ""))
        try Data().write(to: next)
        try FileManager.default.setAttributes([.modificationDate: Date() + 600], ofItemAtPath: next.path)
        #expect(try run(path: "/nonexistent") == (0, ""))
        try FileManager.default.setAttributes([.modificationDate: Date() - 60], ofItemAtPath: next.path)
        #expect(try run(path: "/usr/bin:/bin") == (0, "queue-ask\n"))
    }

    // MARK: - What Claude is told

    // spectra-scenario: account-queue / The next prompt / Once and only in that session
    @Test func `The next prompt of that session gets the question once`() throws {
        due()
        let line = try #require(h.breakLine("s1"))
        let store = PendingStore(root: h.data)
        func prompt(_ session: String) -> String { PendingHintHook.handle(sessionID: session, store: store, queue: h.hints) }
        #expect(prompt("s2").isEmpty)
        let hint = prompt("s1")
        let question = try #require(h.queue?.question?.text)
        #expect(hint.contains(question) && line.contains(question))
        #expect(hint.contains("/plugin/bin/cswap-connector-wrapper.sh' queue switch \(b)`"))
        #expect(hint.contains("CLAUDE_PLUGIN_DATA='\(h.data.path)'"))
        #expect(hint.contains("If this prompt does not answer it, go on with the prompt"))
        #expect(prompt("s1").isEmpty)
    }

    @Test func `A question that was answered elsewhere is not handed over`() {
        due()
        _ = h.breakLine("s1")
        _ = h.subject.answer(b)
        #expect(h.hints.forPrompt("s1") == nil)
    }

    @Test func `A pause and a new order are handed over too`() {
        h.set()
        h.active = c
        _ = h.breakLine("s1")
        #expect(h.hints.forPrompt("s1")?.contains("queue resume`") == true)
        let other = QueueHarness()
        other.set()
        other.resets[c] = start + 86400
        _ = other.breakLine("s1")
        #expect(other.hints.forPrompt("s1")?.contains("queue set <the accounts in that order>`") == true)
    }

    func context() throws -> String {
        let output = SessionContext.output(reader: h.reader, queue: h.hints)
        let object = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
        return try #require((object["hookSpecificOutput"] as? [String: Any])?["additionalContext"] as? String)
    }

    // spectra-scenario: session-usage-context / An open question / A new session knows the open question
    @Test func `A new session knows the order and the open question`() throws {
        due()
        _ = h.breakLine("s1")
        let before = h.queue
        let text = try context()
        #expect(text.hasPrefix("cswap accounts\n"))
        #expect(text.contains("\n\ncswap queue: \(a) (in use), \(b), \(c). Next is \(b)."))
        let question = try #require(before?.question?.text)
        #expect(text.contains(question) && text.contains("may not have seen"))
        #expect(h.queue == before)
    }

    // spectra-scenario: session-usage-context / No queue / Nothing is added
    @Test func `Without a queue a new session gets what it got before`() throws {
        #expect(try !context().contains("queue"))
        #expect(try context() == AccountsBlock().render(h.list))
        #expect(!FileManager.default.fileExists(atPath: h.store.folder.path))
    }

    @Test func `A new session knows a pause and a queue that goes on`() throws {
        h.set { $0.stop("the reason", start) }
        #expect(try context().contains("It is paused, because the reason."))
        h.set { $0.rules.goOnWithoutAnswer = true }
        #expect(try context().contains("It switches without asking."))
        h.set { $0.once = true; $0.stop("x", start) }
        #expect(try !context().contains("cswap queue:"))
    }

    /// The fake cswap has no `auto`, so its own proposal would end the test.
    // spectra-scenario: switch-proposal / The limit is reached without an answer / The queue decides, not cswap
    @Test func `After a rate limit the next account of the queue is proposed`() throws {
        h.used = [a: 100, b: 99, c: 20]
        h.set()
        let store = PendingStore(root: h.data)
        let shown = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: h.reader, store: store, queue: h.hints, now: h.clock)
        #expect(shown.contains("Next in the queue is \(c)"))
        let hint = PendingHintHook.handle(sessionID: "s1", store: store, queue: h.hints, now: h.clock)
        #expect(hint.contains("Next in the queue is \(c)") && hint.contains("queue switch \(c)`"))
        #expect(!hint.contains(b))
    }

    @Test func `After a rate limit a queue that goes on says that it switches by itself`() {
        h.used[a] = 100
        h.set { $0.rules.goOnWithoutAnswer = true }
        #expect(h.hints.afterLimit(h.reader, start)?.text.contains("may switch to \(b) by itself") == true)
        h.set { $0.stop("x", start) }
        #expect(h.hints.afterLimit(h.reader, start) == nil)
    }
}
