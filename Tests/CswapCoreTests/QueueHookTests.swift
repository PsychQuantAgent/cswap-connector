import Foundation
import Testing
@testable import CswapCore

/// What the user reads at a break, and what Claude is told about the queue.
struct QueueHookTests {
    let h = QueueHarness()

    func due() {
        h.used[a] = 81
        h.set()
        h.remind()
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

    // spectra-scenario: account-queue / Two sessions at the same moment / Eight hooks and one line
    @Test func `Of eight hooks at the same time, one tells it`() {
        due()
        let lock = NSLock()
        nonisolated(unsafe) var lines: [String] = []
        DispatchQueue.concurrentPerform(iterations: 8) { number in
            if let line = h.breakLine("s\(number)") { lock.withLock { lines.append(line) } }
        }
        #expect(lines.count == 1)
        #expect(h.switches.isEmpty)
    }

    // spectra-scenario: account-reminders / A percentage is reached / At 80 and 90
    @Test func `A reminder names the usage, the limit and the next account, and asks nothing`() throws {
        h.set()
        h.remind(a, [80, 90])
        var lines: [Double: String] = [:]
        for used in [79.0, 81, 85, 91, 97] {
            h.used[a] = used
            lines[used] = h.breakLine()
            h.pass(minutes: 11)
        }
        #expect(lines.keys.sorted() == [81, 91])
        #expect(lines[81] == "cswap queue: \(a) has used 81% of its week, which resets \(QueueText.time(resetOf[a]!, now: start)). At 98% the queue switches to \(b), which has 60% left.", "\(lines)")
        #expect(lines.values.allSatisfy { !$0.contains("?") && !$0.contains("\n") } && h.switches.isEmpty)
    }

    // spectra-scenario: account-reminders / Up to the limit in silence / From 10 to 98 percent
    @Test func `Without a reminder nothing is said up to the limit`() {
        h.resets[b] = start + 11 * 3600
        h.used[b] = 20
        h.set()
        for used in [10.0, 80, 95, 97.9] {
            h.used[a] = used
            #expect(h.breakLine() == nil, "\(used)")
            h.pass(minutes: 11)
        }
        h.used[a] = 98
        #expect(!h.subject.step() && h.switches == [b])
    }

    @Test func `cswap is read at most every ten minutes`() {
        h.set()
        #expect(h.breakLine() == nil && h.reads == 1)
        h.pass(minutes: 9)
        #expect(h.breakLine() == nil && h.reads == 1)
        h.pass(minutes: 1.1)
        h.used[a] = 81
        h.remind()
        #expect(h.breakLine() != nil && h.reads == 2)
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil && h.reads == 3)
    }

    // spectra-scenario: account-queue / Nothing is due / A reminder that another read made due
    @Test func `A reminder that is due already needs no other read`() {
        h.set()
        h.remind(a, [80, 95])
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

    @Test func `Answers that nobody reads use up no reminder`() {
        due()
        #expect(h.hook(isScript: true).handle(HookInput(sessionID: "s1", error: nil, backgroundTasks: 0, sessionCrons: 0)).isEmpty)
        #expect(h.reads == 0)
        #expect(h.breakLine() != nil)
    }

    // spectra-scenario: account-queue / Switched by hand / Paused and told once
    @Test func `A switch by hand is told once, and nothing is switched back`() {
        h.set()
        h.active = c
        #expect(h.breakLine() == "cswap queue: the queue is paused: the account in use was changed by hand, from \(a) to \(c). Say `resume` to go on with the account in use now; the queue then switches by itself at 98%.")
        h.pass(minutes: 20)
        #expect(h.breakLine() == nil)
        #expect(h.switches.isEmpty && h.active == c)
    }

    @Test func `A new order is told at once and only once`() {
        h.set()
        h.resets[c] = start + 86400
        #expect(h.breakLine()?.contains("the weekly resets have changed") == true)
        #expect(h.breakLine() == nil)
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
    @Test func `The next prompt of that session gets the pause once`() throws {
        h.set()
        h.active = c
        #expect(h.breakLine("s1") != nil)
        let store = PendingStore(root: h.data)
        func prompt(_ session: String) -> String { PendingHintHook.handle(sessionID: session, store: store, queue: h.hints) }
        #expect(prompt("s2").isEmpty)
        let hint = prompt("s1")
        #expect(hint.contains("changed by hand, from \(a) to \(c)") && hint.contains("cswap_queue_change"))
        #expect(hint.contains("/plugin/bin/cswap-connector-wrapper.sh' queue resume`"))
        #expect(hint.contains("CLAUDE_PLUGIN_DATA='\(h.data.path)'"))
        #expect(hint.contains("If this prompt does not answer it, go on with the prompt"))
        #expect(prompt("s1").isEmpty)
    }

    @Test func `A reminder is for the user alone`() {
        due()
        #expect(h.breakLine("s1") != nil)
        #expect(h.hints.forPrompt("s1") == nil)
    }

    @Test func `A pause that was ended elsewhere is not handed over`() {
        h.set()
        h.active = c
        _ = h.breakLine("s1")
        #expect(h.subject.run(["resume"]).exit == .switched)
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

    // spectra-scenario: session-usage-context / The state of the queue / A new session knows the queue
    @Test func `A new session knows the order, and not the reminders`() throws {
        due()
        _ = h.breakLine("s1")
        let before = h.queue
        let text = try context()
        #expect(text.hasPrefix("cswap accounts\n"))
        #expect(text.contains("\n\ncswap queue: \(a) (in use), \(b), \(c). Next is \(b)."))
        #expect(text.contains("It switches by itself at the limits.") && !text.contains("81% of its week"))
        #expect(h.queue == before)
    }

    // spectra-scenario: session-usage-context / No queue / Nothing is added
    @Test func `Without a queue a new session gets what it got before`() throws {
        #expect(try !context().contains("queue"))
        #expect(try context() == AccountsBlock().render(h.list))
        #expect(!FileManager.default.fileExists(atPath: h.store.folder.path))
    }

    @Test func `A new session knows a pause`() throws {
        h.set { $0.stop("the reason", start) }
        #expect(try context().contains("It is paused, because the reason."))
        #expect(try !context().contains("It switches by itself at the limits."))
        h.set { $0.once = true; $0.stop("x", start) }
        #expect(try !context().contains("cswap queue:"))
    }

    /// The fake cswap has no `auto`, so its own proposal would end the test.
    // spectra-scenario: switch-proposal / The limit is reached / The queue decides, not cswap
    @Test func `After a rate limit the queue switches, and not Claude`() throws {
        h.used = [a: 100, b: 99, c: 20]
        h.set()
        let store = PendingStore(root: h.data)
        let shown = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: h.reader, store: store, queue: h.hints, now: h.clock)
        #expect(shown.contains(c))
        let hint = PendingHintHook.handle(sessionID: "s1", store: store, queue: h.hints, now: h.clock)
        #expect(hint.contains("may switch to \(c) by itself") && hint.contains("Do not switch now") && !hint.contains("queue switch"))
        #expect(!hint.contains(b))
    }

    @Test func `After a rate limit a paused queue proposes nothing`() {
        h.used[a] = 100
        h.set()
        #expect(h.hints.afterLimit(h.reader, start)?.text.contains("may switch to \(b) by itself") == true)
        h.set { $0.stop("x", start) }
        #expect(h.hints.afterLimit(h.reader, start) == nil)
    }
}
