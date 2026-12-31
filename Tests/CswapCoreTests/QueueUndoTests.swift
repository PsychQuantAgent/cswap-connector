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

    // spectra-scenario: account-limits / It cannot be taken back / A cancelled switch stays cancelled
    @Test func `Undo never brings a switch in advance back`() {
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false)).exit == .switched)
        run("limit c 85")
        #expect(h.subject.cancel().exit == .switched)
        run("undo")
        h.used[a] = 97
        #expect(h.subject.step() && h.active == a && !h.agent.isRegistered && (try? h.store.readLimits().get().accounts) == [])
    }

    // spectra-scenario: account-limits / What undo needs cannot be written / A switch in advance since then
    @Test(arguments: [true, false])
    func `A queue from before a switch in advance does not come back`(byStop: Bool) {
        run("set a b c")
        run("rules --go-on")
        run("stop")
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false)).exit == .switched)
        if byStop { run("stop") } else { _ = h.subject.cancel() }
        #expect(run("undo").line.contains("there is no change to take back") && h.queue?.needsAgent != true)
    }

    /// The limits are stored, and the queue is not yet.
    @Test func `After a stop between the two files, undo takes the limits back`() throws {
        run("set a b c")
        let queue = try Data(contentsOf: h.store.file)
        run("limit b 60")
        try queue.write(to: h.store.file)
        #expect(run("undo").exit == .switched && h.queue?.limits == [] && h.queue?.emails == [a, b, c])
    }

    @Test func `Undo leaves the report of a later run alone`() {
        run("set a b c --once")
        run("stop")
        h.reports.add("\(EndReports.heading) another run ended")
        #expect(run("undo").exit == .switched && h.reports.hasCurrent)
    }

    /// Without the record that this version keeps.
    func byOlderVersion(_ line: String) throws {
        let record = try? Data(contentsOf: h.store.limitsFile)
        run(line)
        if let record { try record.write(to: h.store.limitsFile) }
    }

    // spectra-scenario: account-limits / It cannot be taken back / Changed by an older version
    @Test(arguments: ["stop", "move c 2"])
    func `A change of an older version is not taken back with it`(change: String) throws {
        run("set a b c")
        run("rules --go-on")
        run("rules --wait")
        try byOlderVersion(change)
        let before = h.queue
        #expect(run("undo").exit == .badArguments && h.queue == before && h.queue?.rules.goOnWithoutAnswer != true)
    }

    // spectra-scenario: account-limits / An order is taken back / The question about a new order stays
    @Test func `The question about a new order stays when the order does`() {
        run("set a b c")
        run("limit b 85")
        h.resets[b] = resetOf[b]! + 5 * 86400
        h.pass(minutes: 11)
        run("show")
        #expect(h.queue?.newOrder != nil)
        #expect(run("undo").exit == .switched && h.queue?.newOrder != nil)
        run("set a b c")
        run("limit b 85")
    }

    // spectra-scenario: account-limits / An order is taken back / A reset before its time
    @Test func `An account whose week has reset early stays at the end too`() {
        run("set a b c")
        run("rules --ask-at 70")
        h.resets[b] = start + 86400
        h.pass(minutes: 11)
        run("show")
        h.clock = start + 86400 + 3600
        h.resets[b] = start + 8 * 86400
        run("show")
        #expect(h.queue?.emails == [a, c, b])
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, c, b])
    }

    // spectra-scenario: account-limits / The queue has ended / Its limit is taken back
    @Test func `A limit is taken back after the queue has ended`() {
        run("set a b --once")
        run("limit b 60")
        #expect(h.subject.answer(b).exit == .switched && h.queue?.state == .ended)
        // This changes nothing, so the limit is still the last change.
        run("stop")
        #expect(run("undo").exit == .switched && (try? h.store.readLimits().get().accounts) == [])
    }

    @Test func `A queue that goes round once comes back whole or not at all`() {
        run("set a b --once")
        run("add c")
        #expect(h.subject.answer(b).exit == .switched)
        #expect(run("undo").line.contains("only one account would be left") && h.queue?.emails == [b, c])
        run("stop")
        #expect(h.reports.hasCurrent)
        #expect(run("undo").exit == .switched && h.queue?.state == .running && !h.reports.hasCurrent)
        run("stop")
        h.active = c
        #expect(run("undo").line.contains("a queue that goes round once ends with that") && h.store.read() == .none)
    }

    @Test func `Undo of a pause has the checks of resume`() {
        h.set { $0.isUnclear = true }
        run("pause")
        #expect(run("undo").line.contains("does not know which accounts are meant") && h.queue?.state == .paused)
    }

    @Test func `An organization that is known only now does not matter`() {
        run("set a b c")
        run("move c 2")
        h.set(h.queue!.accounts.map(\.id.email)) { $0.edition = try! h.store.readLimits().get().last!.edition }
        #expect(run("undo").exit == .switched && h.queue?.emails == [a, b, c])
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
