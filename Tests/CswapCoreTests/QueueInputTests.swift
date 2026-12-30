import Foundation
import Testing
@testable import CswapCore

/// What comes from outside: a tool call, a stored file, the answer of cswap, and the time of a hook.
struct QueueInputTests {
    let h = QueueHarness()

    private func change(_ input: [String: Any]) -> String {
        guard case .done(let output) = QueueTools.change(h.subject, input: Data(jsonString(input).utf8)) else { return "asked" }
        return (output.isError ? "error: " : "") + output.texts[0]
    }

    // spectra-scenario: usage-mcp-tools / Input that does not fit / A place far outside the list
    @Test func `A number without bounds is refused and stops nothing`() {
        h.set()
        for place in [Int.min, -1, 0, 4, Int.max] {
            #expect(change(["action": "move", "account": b, "position": place]).contains("the place must be from 1 to 3"), "\(place)")
        }
        #expect(change(["action": "move", "account": b, "position": 1e300]).contains("a whole number"))
        #expect(change(["action": "rules", "askAt": 1e300]).contains("from 40 to 99"))
        #expect(QueueTools.cannotAsk(input: Data(#"{"action":"rules","leaveAt":1e300}"#.utf8)).isError)
        #expect(AccountsBlock.formatPercent(1e300).hasSuffix("%") && AccountsBlock.formatPercent(99.9) == "99.9%" && AccountsBlock.formatPercent(80) == "80%")
        #expect(h.queue?.emails == [a, b, c])
    }

    // spectra-scenario: usage-mcp-tools / Input that does not fit / An empty value
    @Test func `A parameter without a value is refused`() {
        h.set()
        for input: [String: Any] in [["action": "add", "account": c, "position": NSNull()], ["action": "rules", "askAt": 70, "leaveAt": NSNull()],
                                     ["action": "set", "accounts": [a, b], "dryRun": NSNull()]] {
            #expect(change(input).hasPrefix("error: "), "\(input)")
        }
        #expect(h.queue?.rules.askAt == 80 && h.queue?.emails == [a, b, c])
    }

    // spectra-scenario: account-queue / A broken file / Values that no change can set
    @Test func `A file with values out of range counts as damaged`() throws {
        h.set { $0.every = 60 }
        let whole = try String(contentsOf: h.store.file, encoding: .utf8)
        for (old, new) in [(#""askAt" : 80"#, #""askAt" : 5"#), (#""leaveAt" : 99"#, #""leaveAt" : 0"#), (#""every" : 60"#, #""every" : 0"#),
                           ("\"email\" : \"\(c)\"", "\"email\" : \"\(b)\"")] {
            let text = whole.replacingOccurrences(of: old, with: new)
            #expect(text != whole)
            try text.write(to: h.store.file, atomically: true, encoding: .utf8)
            #expect(h.store.read() == .unreadable("\(h.store.file.path) is damaged"), "\(new)")
        }
    }

    // spectra-scenario: cswap-reader / Texts with control characters / A line break in an alias
    @Test func `Control characters and line breaks do not come through`() throws {
        let list = accounts(usage(50))
        #expect(!list.isEmpty)
        let json = queueList(active: a, [:], aliases: [b: "work\n* fake\u{1b}[31m\u{2028}x\u{202e}"])
        let (r, _) = reader(list: .result(0, json))
        let read = try r.accounts().get()
        #expect(read[1].alias == "work * fake [31m x" && read[1].email == b)
        #expect(read.map(\.usage) == accounts(json).map(\.usage), "nothing else changes")
        let (broken, _) = reader(list: .result(1, #"{"schemaVersion":1,"error":{"message":"lock\nbusy"}}"#))
        #expect(broken.accounts() == .failure(.cswapError("lock busy")))
    }

    // spectra-scenario: usage-mcp-tools / The queue as text and as JSON / The last switches
    @Test func `The JSON has the last switches too`() throws {
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        let json = try #require(JSONSerialization.jsonObject(with: Data(h.subject.show().json.utf8)) as? [String: Any])
        let last = try #require(json["lastSwitches"] as? [[String: Any]])
        #expect(last.count == 1 && last[0]["from"] as? String == a && last[0]["to"] as? String == b && last[0]["at"] as? String == SwitchAt.timestamp(start))
        #expect(QueueTools.showDescription.contains("Changes no setting and switches nothing."))
    }

    // MARK: - After a rate limit

    /// A cswap that hangs until its time is over.
    private final class HangingCswap: CommandRunner, @unchecked Sendable {
        private(set) var timeouts: [TimeInterval] = []
        func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
            timeouts.append(timeout)
            Thread.sleep(forTimeInterval: arguments.first == "list" ? 0.2 : 0)
            throw CommandFailure.timedOut
        }
    }

    // spectra-scenario: switch-proposal / cswap hangs after a rate limit / With a queue
    @Test func `Both reads after a rate limit share the time of the hook`() throws {
        h.set([a, b]) { $0.accounts[1].used7d = 100 }
        let cswap = HangingCswap(), store = PendingStore(root: h.data)
        let shown = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: Reader(runner: cswap, platformSupported: true), store: store, queue: h.hints, now: h.clock, readTime: 0.5)
        #expect(shown.isEmpty && cswap.timeouts.count == 2)
        #expect(cswap.timeouts.first.map { $0 <= 0.5 } == true && cswap.timeouts.last.map { $0 <= 0.3 } == true)
        let hooks = try String(contentsOf: WrapperTests.plugin.appendingPathComponent("hooks/hooks.json"), encoding: .utf8)
        let limit = try #require(hooks.firstMatch(of: /stop-failure", "timeout": (\d+)/).flatMap { Double($0.1) })
        #expect(StopFailureHook.readTime + 1 < limit)
    }

    // spectra-scenario: account-queue / A rate limit while the queue goes on / Not due yet
    @Test func `After a rate limit nothing is promised that is not due`() {
        h.set { $0.rules.goOnWithoutAnswer = true }
        let text = h.hints.afterLimit(h.reader, start)?.text
        #expect(text?.contains("may switch to \(b) by itself at 99%") == true && text?.contains("minutes") == false)
    }

    // spectra-scenario: account-queue / A rate limit while the queue goes on / The target of a switch in advance is full
    @Test func `A single switch names its target only when it can be taken`() {
        h.keys = [a, b]
        _ = h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false))
        #expect(h.hints.afterLimit(h.reader, start)?.name == b)
        h.used[b] = 99
        #expect(h.hints.afterLimit(h.reader, start) == nil)
        h.used[b] = .some(nil)
        #expect(h.hints.afterLimit(h.reader, start) == nil)
    }

    // MARK: - switch-at

    // spectra-scenario: switch-at / A dry run / cswap does not answer
    @Test func `A dry run reads once`() {
        let h = SwitchAtHarness(ScriptedCswap([.failure(.timedOut)]))
        #expect(h.run(dryRun: true).exit == .cannotRead)
        #expect(h.cswap.reads == 1 && h.sleeps.isEmpty)
    }

    // spectra-scenario: switch-at / The real limit / A request that fails during the first read
    @Test func `At 100 percent the errors count from the start of the command`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100))]))
        h.cswap.lists(until: 1, usage(100), then: usage(100, active: to))
        let lists = h.beforeRead
        h.beforeRead = {
            lists()
            guard h.cswap.reads == 1 else { return }
            h.stop()
            h.advance(4)
        }
        #expect(h.run(at: 100).exit == .switched)
        #expect(h.cswap.switches.count == 1 && h.switchTimes.first.map { $0 < start + 60 } == true)
    }
}
