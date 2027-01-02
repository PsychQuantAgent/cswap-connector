import Foundation
import Testing
@testable import CswapCore

/// `switch-at` in a terminal, beside a queue and other processes: what it decides from, and what stays of its switch.
struct SwitchAtStartTests {
    let h = QueueHarness()
    final class Lines { var all: [String] = [] }
    let lines = Lines()

    /// With the store and the clock of the queue. `cswap switch` that does not answer takes its 120 seconds.
    func watch(at percent: Double = 98, until: Date = start + 3600) -> SwitchAtOutcome {
        SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0 }, log: { lines.all.append($0) },
                 store: h.store, announce: { _ in })
            .run(SwitchAtOptions(from: a, to: b, at: percent, until: until, interval: 60, dryRun: false), limits: LimitErrorSearch(folder: h.logs.folder))
    }

    var toB: [SwitchRecord] { h.history.filter { $0.to.stored == b } }

    /// Holds the lock from another thread while `body` runs, for as long as `seconds` or until `release`.
    func whileLocked(seconds: Double, then change: @escaping @Sendable () -> Void = {}) {
        let store = h.store, held = DispatchSemaphore(value: 0)
        Thread.detachNewThread { _ = store.withLock(waiting: 1, creating: true) { held.signal(); Thread.sleep(forTimeInterval: seconds); change() }; held.signal() }
        held.wait()
    }

    // spectra-scenario: switch-at / Something changes while it waits for another process / Switched by hand meanwhile
    @Test func `It decides again after it has waited for the lock`() {
        h.used[a] = 99
        let h = h
        whileLocked(seconds: 1) { h.active = c }
        let outcome = watch(at: 99)
        #expect(outcome == SwitchAtOutcome(exit: .activeChanged, line: "not switched: the active account is \(c), not \(a)"))
        #expect(h.switches.isEmpty && h.active == c && h.history.isEmpty)
    }

    // spectra-scenario: switch-at / Its result is unknown / Ended at its end time
    @Test func `A switch with an unknown result counts from its start`() {
        h.set()
        h.used[a] = 98.5
        h.behaviour = [.timesOut]
        h.onSwitch = { if h.switches.count == 1 { h.clock += 120 } }
        #expect(watch(until: start + 125).exit == .switchFailed)
        h.clock = start + 130
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
        #expect(toB.count == 1 && toB[0].at == start && toB[0].why.contains("not known whether it worked"))
        h.clock = start + 180
        #expect(h.subject.answer(c).exit == .switched)
        #expect(h.switches == [b, c] && h.history.map(\.to.stored) == [b, c])
    }

    // spectra-scenario: switch-at / Its result is unknown / Stopped with Ctrl-C
    @Test func `The start is in the history while cswap switches`() throws {
        h.used[a] = 99
        nonisolated(unsafe) var during: [SwitchRecord] = []
        h.onSwitch = { during = h.history }
        #expect(watch().exit == .switched)
        let record = try #require(during.first)
        #expect(during.count == 1 && record.from.stored == a && record.to.stored == b && record.confirmed == nil)
        #expect(record.why.contains("not known whether it worked"))
        #expect(h.history.count == 1 && h.history[0].confirmed == start && !h.history[0].why.contains("not known"))
    }

    @Test func `After a stop the switch counts for a new queue too`() {
        h.used[a] = 99
        let copy = temporaryDirectory().appendingPathComponent("saved")
        h.onMoment = { if $0 == .switched, h.switches.count == 1 { try! FileManager.default.copyItem(at: h.root, to: copy) } }
        _ = watch()
        try! FileManager.default.removeItem(at: h.root)
        try! FileManager.default.moveItem(at: copy, to: h.root)
        h.clock = start + 20
        #expect(h.subject.change(.set([b, c], once: false)).exit == .switched)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago") && h.switches == [b])
    }

    // spectra-scenario: switch-at / The result is unknown / Three minutes, not one
    // spectra-scenario: switch-at / The history / One line for one switch
    @Test func `After an unknown result the next attempt comes after three minutes`() {
        h.used[a] = 99
        nonisolated(unsafe) var times: [Double] = []
        h.onSwitch = { times.append(h.clock.timeIntervalSince(start)) }
        h.behaviour = [.timesOut]
        #expect(watch().exit == .switched)
        #expect(times == [0, 180])
        #expect(h.history.count == 2 && h.history[0].confirmed == nil && h.history[1].at == start + 180 && h.history[1].confirmed == start + 180)

        let other = SwitchAtStartTests()
        other.h.used[a] = 99
        other.h.behaviour = [.fails]
        #expect(other.watch().exit == .switched)
        #expect(other.h.switches == [b, b] && other.h.history.count == 1 && other.h.history[0].confirmed == start + 60)
    }

    // spectra-scenario: switch-at / The history / Seen while another process has the lock
    @Test func `A late success is written down, or it says that it is not`() {
        func late(locked: Bool) -> (SwitchAtOutcome, SwitchAtStartTests) {
            let test = SwitchAtStartTests(), h = test.h
            h.used[a] = 99
            h.behaviour = [.timesOut]
            // The read after the switch still has a, and the next one has b.
            h.onMoment = { if $0 == .listing, h.reads == 4 { h.active = b; if locked { test.whileLocked(seconds: 11) } } }
            return (test.watch(), test)
        }
        let (free, first) = late(locked: false)
        #expect(free.exit == .switched && first.toB.count == 1 && first.toB[0].confirmed == start + 60)
        #expect(!first.lines.all.contains { $0.contains("history") })
        let (busy, second) = late(locked: true)
        #expect(busy.exit == .switched && second.toB.count == 1 && second.toB[0].confirmed == nil)
        #expect(second.lines.all.contains { $0.contains("the history could not be completed") })
    }

    // spectra-scenario: switch-at / The history / No history, no switch
    @Test func `Without a history nothing is switched`() throws {
        h.used[a] = 99
        try FileManager.default.createDirectory(at: h.store.history, withIntermediateDirectories: true)
        #expect(watch(until: start + 200).exit == .untilPassed)
        #expect(h.switches.isEmpty)
        #expect(lines.all.filter { $0.contains("waiting, because") && $0.contains("history.jsonl cannot be written") }.count == 1)
    }

    // spectra-scenario: switch-at / The history / Failed for certain
    @Test func `A switch that has certainly failed leaves no line`() {
        h.used[a] = 99
        h.behaviour = [.fails]
        #expect(watch(until: start + 30).exit == .switchFailed)
        #expect(h.switches == [b] && h.history.isEmpty)
    }

    /// The queue counts a switch of `switch-at` once, also when it has seen the start before the end.
    @Test func `One switch of switch-at is one switch for the queue`() {
        h.set()
        h.used[a] = 99
        h.behaviour = [.timesOut]
        nonisolated(unsafe) var seen = 0
        h.onMoment = {
            guard $0 == .listing else { return }
            if h.reads == 4 { h.subject.note(h.list); seen = h.queue!.switches.count; h.active = b }
        }
        #expect(watch().exit == .switched && seen == 1)
        h.pass(minutes: 1)
        h.subject.note(h.list)
        #expect(h.queue?.switches.count == 1)
    }

    // MARK: - Attempts of which nobody knows the result

    /// The seconds after the start at which `cswap switch` ran, and how `switch-at` ended.
    func attempts(_ behaviour: [QueueHarness.Behaviour], onSwitch: @escaping (Int) -> Void = { _ in }) -> (times: [Double], outcome: SwitchAtOutcome) {
        h.used[a] = 99
        h.behaviour = behaviour
        nonisolated(unsafe) var times: [Double] = []
        h.onSwitch = { times.append(h.clock.timeIntervalSince(start)); onSwitch(times.count) }
        let outcome = watch(at: 99, until: start + 4 * 3600)
        return (times, outcome)
    }

    // spectra-scenario: switch-at / Nobody knows whether it worked, three times / In a terminal
    @Test func `After three attempts with an unknown result it ends`() {
        let (times, outcome) = attempts(Array(repeating: .timesOut, count: 20))
        #expect(times == [0, 180, 360])
        // Only when the next one would be due, so that a late success is still seen.
        #expect(h.clock == start + 660 && outcome.exit == .switchFailed)
        #expect(outcome.line.contains("`cswap switch` for \(b) was started 3 times within an hour without a known result") && outcome.line.contains("can get accounts flagged"), "\(outcome.line)")
        #expect(toB.count == 3 && toB.allSatisfy { $0.confirmed == nil })
    }

    // spectra-scenario: switch-at / Nobody knows whether it worked, three times / The clock goes back
    @Test(arguments: [300.0, 1800])
    func `A clock that goes back does not take the limit away`(seconds: Double) {
        h.onMoment = { [h] in if $0 == .listing, h.reads == 2 { h.clock -= seconds; h.used[a] = 99 } }
        h.behaviour = Array(repeating: .timesOut, count: 20)
        #expect(watch(at: 99, until: start + 4 * 3600).exit == .switchFailed)
        #expect(h.switches.count == 3)
    }

    // spectra-scenario: switch-at / The clock goes back while the limit is waited for / In a terminal after the clock went back
    @Test(arguments: [(30.0, 3), (90, 3), (1800, 3), (1800, 6)])
    func `A limit error after the clock was set back counts in a terminal`(seconds: Double, stopAt: Int) {
        h.used[a] = 100
        h.onMoment = { [h] in
            guard $0 == .listing else { return }
            if h.reads == 3 { h.clock -= seconds }
            if h.reads == stopAt { h.stop(a) }
        }
        #expect(watch(at: 100, until: start + 1200).exit == .switched && h.switches == [b], "\(lines.all)")
    }

    @Test func `After the third attempt it does not say that it tries again`() {
        // The list right after the third one cannot be read, so its message is another one.
        nonisolated(unsafe) var unread = 0
        h.onMoment = { [h] in if $0 == .listing { h.readable = unread == 0; unread = 0 } }
        _ = attempts(Array(repeating: .timesOut, count: 4)) { if $0 == 3 { unread = 1 } }
        let failed = lines.all.filter { $0.contains("switch attempt failed") }
        #expect(h.switches.count == 3 && failed.count == 2, "\(failed)")
        #expect(failed.first?.hasSuffix("trying again") == true && failed.last?.contains("trying again") == false, "\(failed)")
    }

    @Test func `An earlier run does not count`() {
        #expect(attempts(Array(repeating: .timesOut, count: 20)).times.count == 3)
        h.clock += 300
        let second = h.clock.timeIntervalSince(start)
        #expect(attempts([.timesOut, .timesOut, .works]).outcome.exit == .switched)
        #expect(h.switches.count == 6 && second < 3600)
    }

    // spectra-scenario: switch-at / Nobody knows whether it worked, three times / The third one worked after all
    @Test func `A late success of the third attempt is still seen`() {
        let h = h
        h.onMoment = { if $0 == .listing, h.switches.count == 3, h.clock > start + 360 { h.active = b } }
        let (times, outcome) = attempts(Array(repeating: .timesOut, count: 20))
        #expect(times.count == 3 && outcome.exit == .switched && toB.last?.confirmed != nil)
    }

    // spectra-scenario: switch-at / Nobody knows whether it worked, three times / Certain failures do not count
    @Test func `An attempt that has certainly failed does not count`() {
        let (times, outcome) = attempts(Array(repeating: .fails, count: 40))
        #expect(times.count > 20 && outcome.exit == .switchFailed && outcome.line.contains("tried \(times.count) times before"))

        let mixed = SwitchAtStartTests()
        let (all, end) = mixed.attempts([.timesOut, .fails, .timesOut, .fails, .timesOut, .timesOut, .timesOut])
        #expect(all.count == 5 && end.exit == .switchFailed && end.line.contains("3 times within an hour"), "\(all) \(end.line)")
    }

    // spectra-scenario: switch-at / Nobody knows whether it worked, three times / An hour later
    @Test func `An attempt from more than an hour ago does not count`() {
        // The Mac sleeps after the second one.
        let (times, outcome) = attempts([.timesOut, .timesOut, .timesOut, .works]) { if $0 == 2 { h.clock += 2 * 3600 } }
        #expect(times.count == 4 && outcome.exit == .switched, "\(times) \(outcome.line)")
    }

    @Test func `Every attempt between the two accounts with an unknown result is counted`() {
        h.clock = start + 1800
        func put(_ minutes: Double, _ from: String = a, _ to: String = b, by: SwitchRecord.Origin = .switchAt, confirmed: Bool = false) {
            let at = start + minutes * 60
            _ = h.store.withLock(waiting: 1, creating: true) { h.store.put(SwitchRecord(at: at, from: AccountID(from), to: AccountID(to), why: "x", by: by, confirmed: confirmed ? at : nil)) }
        }
        var count: Int { h.store.unknownAttempts(from: AccountID(a), to: AccountID(b), since: start, h.clock) }
        put(1)
        #expect(count == 1)
        put(2, confirmed: true)
        put(3, a, c)
        put(4, c, b)
        put(-5)
        #expect(count == 1)
        put(5, by: .queue)
        put(6, by: .answer)
        put(7)
        #expect(count == 4)
    }

    // MARK: - At the end time

    static let reasons: [(String, @Sendable (QueueHarness) -> Void, String)] = [
        ("unknown", { $0.used[a] = 99; $0.used[b] = .some(nil) }, "while the usage of \(b) was unknown"),
        ("too early", { h in
            h.used[a] = 99
            _ = h.store.withLock(waiting: 1, creating: true) { h.store.put(SwitchRecord(at: h.clock - 60, from: AccountID(c), to: AccountID(a), why: "x", by: .answer)) }
        }, "before the switch was possible, although \(a) had reached 95%: the last switch was less than 3 minutes ago"),
        ("not reached", { $0.used[a] = 50 }, "before \(a) reached 95%"),
        ("no reading", { $0.readable = false }, "and cswap could not be read at the end"),
    ]

    // spectra-scenario: switch-at / The end time passes / In the terminal
    @Test(arguments: reasons.indices)
    func `The last line has the reason that held at the end`(index: Int) {
        let (name, change, reason) = Self.reasons[index]
        h.onMoment = { if $0 == .listing, h.reads == 2 { change(h) } }
        let outcome = watch(at: 95, until: start + 90)
        #expect(outcome.exit == .untilPassed && outcome.line.hasPrefix("not switched: \(SwitchAt.timestamp(start + 90)) passed \(reason)"), "\(name): \(outcome.line)")
    }

    // spectra-scenario: switch-at / The end time passes / In the background
    @Test(arguments: reasons.indices)
    func `The report has the same reason`(index: Int) {
        let (name, change, reason) = Self.reasons[index]
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 90, interval: 60, dryRun: false)).line.hasPrefix("registered: "))
        h.clock = start + 90
        change(h)
        h.subject.runStep()
        let report = h.reports.take().joined()
        #expect(report.contains("not switched: \(SwitchAt.timestamp(start + 90)) passed \(reason)"), "\(name): \(report)")
        #expect(h.switches.isEmpty && !h.agent.isRegistered)
    }
}
