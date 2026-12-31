import Foundation
import Testing
@testable import CswapCore

/// Every switch counts once, from the moment when it was seen, whatever happens around it.
struct QueueCountTests {
    let h = QueueHarness()

    /// The stored queue while cswap switches: what is left when the program is stopped before it stores the result.
    func switchAndCrash(to account: String) {
        nonisolated(unsafe) var during: Data?
        h.onSwitch = { during = try? Data(contentsOf: h.store.file) }
        #expect(h.subject.answer(account).exit == .switched)
        h.onSwitch = {}
        try! during!.write(to: h.store.file)
    }

    // spectra-scenario: account-queue / Shortly after a switch / It is not known whether the last one worked
    @Test func `A switch that may have worked counts for the three minutes`() {
        h.set()
        h.behaviour = [.timesOut]
        #expect(h.subject.answer(b).line.contains("it is not known"))
        h.pass(minutes: 2)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
        h.pass(minutes: 1)
        #expect(h.subject.answer(c).exit == .switched && h.switches == [b, c])
    }

    // spectra-scenario: account-queue / Shortly after a switch / Switched by hand before anyone looked
    @Test func `A switch that may have worked counts although a third account is in use`() {
        h.set()
        h.behaviour = [.timesOut]
        #expect(h.subject.answer(b).line.contains("it is not known"))
        h.active = c
        h.pass(minutes: 2)
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.history.map(\.to.stored) == [b])
        #expect(h.subject.change(.resume).exit == .switched)
        #expect(h.subject.answer(a).line.contains("less than 3 minutes ago"))
        h.pass(minutes: 3)
        #expect(h.subject.answer(a).exit == .switched && h.switches == [b, a])
    }

    // spectra-scenario: account-queue / Shortly after a switch / A slow switch
    @Test func `The three minutes begin when the switch was seen`() {
        h.onSwitch = { h.clock += 100 }
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        h.pass(minutes: 2)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
        #expect(h.subject.change(.stop).exit == .switched && h.subject.change(.set([a, b, c], once: false)).exit == .switched)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"), "the history knows it too")
        h.pass(minutes: 1)
        #expect(h.subject.answer(c).exit == .switched)
    }

    // spectra-scenario: account-queue / A switch that failed / Switched by hand afterwards
    @Test func `After a failure that is certain, a change is by hand`() {
        h.behaviour = [.fails]
        h.set()
        #expect(h.subject.answer(b).exit == .switchFailed)
        h.active = b
        h.pass(minutes: 1)
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.queue?.stopped?.text.contains("by hand") == true)
        #expect(h.history.isEmpty && h.notices.isEmpty)
    }

    @Test func `A switch that was not certain can still work later`() {
        h.behaviour = [.timesOut]
        h.set()
        #expect(h.subject.answer(b).exit == .switchFailed)
        h.pass(minutes: 3)
        h.subject.note(h.list)
        #expect(h.queue?.attempt?.failed != nil)
        h.active = b
        h.pass(minutes: 1)
        h.subject.note(h.list)
        #expect(h.queue?.state == .running && h.history.count == 1)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
    }

    // spectra-scenario: account-queue / Stopped in the middle / Everything but the queue was stored
    @Test(arguments: [1.0, 1440])
    func `A crash after the history and the notice repeats neither`(minutes: Double) {
        h.set()
        switchAndCrash(to: b)
        let reader = NoticeReader(session: "s1"), notices = NoticeStore(root: h.data)
        #expect(notices.take(reader, now: h.clock) != nil)
        h.pass(minutes: minutes)
        h.subject.note(h.list)
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == b)
        #expect(h.history.count == 1 && h.queue?.switches == [start])
        #expect(notices.take(reader, now: h.clock) == nil)
    }

    // spectra-scenario: account-queue / Stopped in the middle / Stopped while a switch may still be running
    @Test func `A stop does not forget a switch that may still be running`() {
        h.behaviour = [.timesOut]
        h.set()
        #expect(h.subject.answer(b).exit == .switchFailed)
        h.pass(minutes: 1)
        #expect(h.subject.change(.stop).exit == .switched)
        #expect(h.history.map(\.to.stored) == [b] && h.history[0].confirmed == nil)
        #expect(h.subject.change(.set([a, b, c], once: false)).exit == .switched)
        h.pass(minutes: 1)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
        h.pass(minutes: 1)
        #expect(h.subject.answer(c).exit == .switched)
    }

    // spectra-scenario: account-queue / The account in use is not in the queue / Its target was removed meanwhile
    @Test func `A late switch to an account that was removed pauses the queue`() {
        h.behaviour = [.timesOut]
        h.used[b] = 99
        h.set { $0.rules.goOnWithoutAnswer = true; $0.accounts[1].used7d = 40 }
        h.used[b] = 40
        #expect(h.subject.answer(b).exit == .switchFailed)
        #expect(h.subject.change(.remove(b)).exit == .switched)
        h.active = b
        h.used[b] = 99
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.queue?.stopped?.text == "\(b) is in use and is not in the queue")
        #expect(h.history.map(\.to.stored) == [b] && h.queue?.inUse.stored == b)
        h.pass(minutes: 10)
        _ = h.subject.step()
        #expect(h.switches == [b])
    }

    @Test func `Nothing is due while the account in use is not in the queue`() {
        h.used[a] = 99
        h.set { $0.rules.goOnWithoutAnswer = true; $0.accounts.removeFirst() }
        #expect(!h.subject.step() && h.switches.isEmpty)
    }

    // spectra-scenario: account-queue / Stopped / The file cannot be removed
    @Test func `A stop that did not remove the queue says so`() throws {
        h.set()
        let folder = h.store.folder.path, files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        let outcome = h.subject.change(.stop)
        #expect(outcome.exit == .agentFailed && outcome.line.contains("nothing was changed"))
        #expect(h.queue?.state == .running)
    }

    @Test func `An end that is not stored leaves no report`() throws {
        h.set([a, b]) { $0.once = true; $0.rules.goOnWithoutAnswer = true; $0.rules.exact = true; $0.until = start }
        let folder = h.store.folder.path, files = FileManager.default
        try files.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        _ = h.subject.step()
        try files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder)
        #expect(h.queue?.state == .running && h.reports.take().isEmpty)
        _ = h.subject.step()
        #expect(h.queue?.state == .ended && h.reports.take().count == 1)
    }

    // MARK: - switch-at in the foreground

    /// `switch-at` at 99, with a switch of the queue before it.
    func watch(_ harness: SwitchAtHarness, minutesBefore: Double, dryRun: Bool = false) -> SwitchAtOutcome {
        let old = SwitchRecord(at: start - minutesBefore * 60, from: AccountID(c), to: AccountID(a), why: "x", by: .answer)
        _ = harness.store.withLock(waiting: 1, creating: true) { harness.store.put(old) }
        return harness.run(dryRun: dryRun)
    }

    // spectra-scenario: switch-at / Shortly after another switch / One minute later
    @Test func `switch-at waits until three minutes after the last switch`() {
        let harness = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))]))
        harness.cswap.lists(until: 1, usage(99), then: usage(99, active: b))
        #expect(watch(harness, minutesBefore: 1).exit == .switched)
        #expect(harness.switchTimes == [start + 120])
        #expect(harness.lines.filter { $0.contains("the last switch was less than 3 minutes ago") }.count == 1)
        #expect(harness.store.lastSwitches(9).map(\.to.stored) == [a, b] && harness.store.lastSwitches(9).last?.by == .switchAt)
    }

    // spectra-scenario: switch-at / Shortly after another switch / A dry run
    @Test func `A dry run says that it would wait for the three minutes`() {
        let harness = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))]))
        let outcome = watch(harness, minutesBefore: 1, dryRun: true)
        #expect(outcome.exit == .wouldWait && outcome.line.contains("the last switch was less than 3 minutes ago"))
        #expect(watch(SwitchAtHarness(ScriptedCswap([.result(0, usage(99))])), minutesBefore: 4, dryRun: true).exit == .switched)
    }

    // spectra-scenario: account-queue / Shortly after a switch / The switch of `switch-at`
    @Test func `The queue counts the switch of switch-at`() {
        h.set()
        h.store.put(SwitchRecord(at: start, from: AccountID(a), to: AccountID(b), why: "x", by: .switchAt))
        h.active = b
        h.pass(minutes: 1)
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.subject.change(.resume).exit == .switched)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
    }
}
