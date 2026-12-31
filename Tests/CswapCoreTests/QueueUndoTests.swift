import Foundation
import Testing
@testable import CswapCore

/// Taking back the last change of the user.
struct QueueUndoTests {
    let h = QueueHarness()

    @discardableResult
    func run(_ line: String) -> SwitchAtOutcome {
        h.subject.run(line.split(separator: " ").map { ["a": a, "b": b, "c": c][String($0)] ?? String($0) })
    }

    // spectra-scenario: account-limits / An order is taken back / Moved and back
    @Test func `An order is taken back, and that again`() {
        run("set a b c")
        run("move c 2")
        h.used[b] = 60
        h.pass(minutes: 11)
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, b, c] && h.queue?.accounts[1].used7d == 60)
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, c, b])
        #expect(h.switches.isEmpty)
    }

    // spectra-scenario: account-limits / An order is taken back / A reset in between
    @Test func `An account whose week has reset since then stays at the end`() {
        h.resets[b] = start + 3600
        run("set a b c")
        run("rules --ask-at 70")
        h.resets[b] = start + 3600 + Queue.week
        h.clock = start + 7200
        run("show")
        #expect(h.queue?.emails == [a, c, b])
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, c, b] && h.queue?.rules.askAt == 80)
    }

    // spectra-scenario: account-limits / A limit is taken back / The limit from before
    @Test func `A limit is taken back without a queue`() {
        run("limit b 85")
        run("limit b 60")
        #expect(run("undo").line.contains("After:\nNo queue.\nLimits of single accounts, which stay: \(b) 85%."))
        #expect((try? h.store.readLimits().get().accounts)?.of(AccountID(b))?.always == AccountLimit(85))
    }

    // spectra-scenario: account-limits / The queue was stopped / Stopped and back
    @Test func `A stopped queue comes back`() {
        run("set a b c")
        run("rules --leave-at 90")
        run("stop")
        #expect(run("undo").exit == .switched)
        #expect(h.queue?.emails == [a, b, c] && h.queue?.state == .running && h.queue?.rules.leaveAt == 90)
    }

    // spectra-scenario: account-limits / The queue was stopped / Another account is in use
    @Test func `A stopped queue is paused when someone has switched since then`() {
        run("set a b c")
        run("stop")
        h.active = b
        #expect(run("undo").exit == .switched)
        #expect(h.queue?.state == .paused && h.queue?.stopped?.text.contains("changed by hand") == true && h.queue?.inUse == h.list[1].id)
    }

    // spectra-scenario: account-limits / It cannot be taken back / The new account is in use
    @Test func `It is refused when the account in use was not in the queue`() {
        run("set a b")
        run("add c")
        #expect(h.subject.answer(c).exit == .switched)
        let outcome = run("undo")
        #expect(outcome.exit == .badArguments && outcome.line.contains("\(c) is in use and was not in the queue") && h.queue?.emails.count == 3)
    }

    @Test func `Without a change there is nothing to take back`() {
        #expect(run("undo").line.contains("there is no change to take back"))
        h.set()
        #expect(run("undo").exit == .badArguments)
        run("move c 2 --dry-run")
        run("move c 9")
        #expect(run("undo").exit == .badArguments)
    }

    @Test func `A change that changes nothing is not the last one`() {
        run("set a b c")
        run("rules --ask-at 70")
        run("rules --ask-at 70")
        run("resume")
        #expect(run("undo").exit == .switched && h.queue?.rules.askAt == 80)
    }

    @Test func `Pause and resume are taken back`() {
        run("set a b c")
        run("pause")
        #expect(run("undo").exit == .switched && h.queue?.state == .running && h.queue?.stopped == nil)
        #expect(run("undo").exit == .switched && h.queue?.state == .paused)
    }

    @Test func `The first order is taken back by ending the queue`() {
        run("set a b c")
        #expect(run("undo").exit == .switched && h.store.read() == .none)
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, b, c])
    }

    @Test func `An account that a queue going round once has left does not come back`() {
        run("set a b c --once")
        run("move c 2")
        #expect(h.subject.answer(c).exit == .switched)
        #expect(run("undo").exit == .switched && h.queue?.emails == [b, c])
    }

    @Test func `A dry run of undo stores nothing`() {
        run("set a b c")
        run("move c 2")
        let before = h.queue
        #expect(run("undo --dry-run").line.contains("nothing is stored") && h.queue == before)
    }

    /// A waiting `switch-at` has its own command.
    @Test func `A waiting switch is not touched`() {
        run("set a b c")
        run("stop")
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false)).exit == .switched)
        for line in ["undo", "skip b"] { #expect(run(line).line.contains("switch-at --cancel")) }
        #expect(h.queue?.isSingleSwitch == true)
    }

    @Test func `When the queue cannot be stored, the limits are as before`() throws {
        run("limit b 85")
        run("set a b c")
        let limits = try Data(contentsOf: h.store.limitsFile), launchAgents = h.launchAgents
        // The job cannot be registered.
        try FileManager.default.createDirectory(at: launchAgents.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: launchAgents)
        try Data().write(to: launchAgents)
        #expect(run("rules --go-on").exit == .agentFailed)
        #expect(try h.store.readLimits() == .success(JSONDecoder.limits.decode(AccountLimits.self, from: limits)) && h.queue?.rules.goOnWithoutAnswer == false)
    }
}

private extension JSONDecoder {
    static var limits: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
