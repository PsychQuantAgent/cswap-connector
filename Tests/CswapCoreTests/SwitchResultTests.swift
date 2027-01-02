import Foundation
import Testing
@testable import CswapCore

/// What a switch explains later, by what is known about its result: the queue, `switch-at` in the background and in a terminal.
struct SwitchResultTests {
    let h = QueueHarness()
    final class Lines { var all: [String] = [] }
    let lines = Lines()

    static let byHand = "the account in use was changed by hand, from "

    /// Runs `body`, and leaves the files as they are when the program is stopped at this read of cswap or at the notice.
    func stopped(at moment: QueueHarness.Moment, read: Int = 0, _ body: () -> Void) {
        let copy = temporaryDirectory().appendingPathComponent("saved")
        h.onMoment = { if $0 == moment, read == 0 || h.reads == read { try? FileManager.default.copyItem(at: h.root, to: copy) } }
        body()
        h.onMoment = { _ in }
        try! FileManager.default.removeItem(at: h.root)
        try! FileManager.default.moveItem(at: copy, to: h.root)
    }

    /// `queue switch b` that works, and a list that cannot be read after it.
    func switchUnread() {
        h.set()
        h.onMoment = { if $0 == .switched { h.readable = false } }
        #expect(h.subject.answer(b).exit == .switchFailed)
        h.onMoment = { _ in }
        #expect(h.switches == [b] && h.active == b)
    }

    // MARK: - The queue

    // spectra-scenario: account-queue / Stopped in the middle / Stopped before the list was read
    @Test func `What cswap reported is kept when the program is stopped before it reads`() {
        h.set()
        h.onSwitch = { h.clock += 5 }
        stopped(at: .listing, read: 2) { _ = h.subject.answer(b) }
        h.pass(minutes: 1440)
        h.subject.note(h.list)
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == b)
        #expect(h.history.count == 1 && h.history.first?.confirmed == start + 5)
    }

    // spectra-scenario: account-queue / Stopped in the middle / The start cannot be written
    @Test func `Without a history the queue switches nothing`() throws {
        h.set()
        try FileManager.default.createDirectory(at: h.store.history, withIntermediateDirectories: true)
        let outcome = h.subject.answer(b)
        #expect(h.switches.isEmpty && outcome.exit != .switched && outcome.line.contains("history.jsonl cannot be written"))
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == a && h.queue?.attempt == nil)
    }

    // spectra-scenario: account-queue / The result is seen late / No break for a while
    @Test(arguments: [11.0, 60, 1440])
    func `A switch that cswap reported is the queue's at any age`(minutes: Double) {
        switchUnread()
        h.pass(minutes: minutes)
        h.readable = true
        #expect(h.breakLine() == nil)
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == b)
        #expect(h.history.count == 1 && h.history[0].confirmed == start && h.notices.count == 1)
    }

    // spectra-scenario: account-queue / The result is seen late / Two slow reads in a row
    @Test func `Two slow reads in a row do not pause the queue`() {
        switchUnread()
        h.pass(minutes: 1)
        #expect(h.breakLine() == nil)
        h.pass(minutes: 10)
        h.readable = true
        #expect(h.breakLine() == nil)
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == b)
    }

    // spectra-scenario: account-queue / The result is seen late / The Mac sleeps during the switch
    @Test(arguments: [720.0, 28800.0], [QueueHarness.Behaviour.works, QueueHarness.Behaviour.worksButTimesOut])
    func `A sleep during the switch changes nothing`(seconds: Double, behaviour: QueueHarness.Behaviour) {
        h.set()
        h.behaviour = [behaviour]
        h.onSwitch = { if h.switches.count == 1 { h.clock += seconds } }
        #expect(h.subject.answer(b).exit == .switched)
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == b && h.history.count == 1)
        h.clock += 10
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
    }

    // spectra-scenario: account-queue / Many switches / The first one was seen late
    @Test func `A switch that is seen late counts from its report`() {
        switchUnread()
        h.pass(minutes: 11)
        h.readable = true
        _ = h.breakLine()
        #expect(h.subject.answer(c).exit == .switched)
        h.pass(minutes: 4)
        #expect(h.subject.answer(a).exit == .switched)
        #expect(h.queue?.state == .paused && h.queue?.stopped?.text.contains("switch 3 times within an hour") == true)
    }

    // spectra-scenario: account-queue / Someone goes back by hand after a switch / Stopped after the history
    @Test func `Going back after a switch that worked is a change by hand`() {
        h.set()
        h.used[a] = 99
        stopped(at: .telling) { _ = h.subject.step() }
        let told = h.notices.count
        h.pass(minutes: 5)
        h.active = a
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.queue?.stopped?.text == "\(Self.byHand)\(b) to \(a)")
        h.pass(minutes: 300)
        h.active = b
        h.subject.note(h.list)
        _ = h.subject.step()
        #expect(h.queue?.state == .paused && h.switches == [b] && h.notices.count == told)
    }

    // spectra-scenario: account-queue / Someone goes back by hand after a switch / A third account
    @Test func `The history says that a switch worked when cswap said so`() {
        switchUnread()
        h.pass(minutes: 5)
        h.readable = true
        h.active = c
        h.subject.note(h.list)
        #expect(h.queue?.stopped?.text == "\(Self.byHand)\(b) to \(c)")
        #expect(h.history.count == 1 && h.history[0].confirmed == start && !h.history[0].why.contains("not known"))
    }

    // MARK: - A switch of `switch-at` while the queue runs

    static let bySwitchAt = "`switch-at` changed the account in use, from "

    /// What the history has of a switch of `switch-at`.
    func put(_ from: String, _ to: String, at: Date, confirmed: Date?) {
        _ = h.store.withLock(waiting: 1, creating: true) { h.store.put(SwitchRecord(at: at, from: AccountID(from), to: AccountID(to), why: "x", by: .switchAt, confirmed: confirmed)) }
    }

    // spectra-scenario: account-queue / `switch-at` in a terminal while the queue runs / It is named
    @Test func `The pause names switch-at when that has switched`() {
        h.set()
        h.used[a] = 99
        let outcome = SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0 }, log: { _ in }, store: h.store)
            .run(SwitchAtOptions(from: a, to: b, at: 99, until: start + 3600, interval: 60, dryRun: false), limits: LimitErrorSearch(folder: h.logs.folder))
        #expect(outcome.exit == .switched)
        #expect(h.breakLine()?.hasPrefix("cswap queue: the queue is paused: \(Self.bySwitchAt)\(a) to \(b). Say `resume`") == true)
        #expect(h.queue?.state == .paused && h.queue?.inUse.stored == b)
    }

    // spectra-scenario: account-queue / `switch-at` in a terminal while the queue runs / A change by hand after it
    @Test func `An older switch of switch-at does not explain a later change by hand`() {
        h.set()
        put(a, b, at: h.clock, confirmed: h.clock)
        for (account, text) in [(b, "\(Self.bySwitchAt)\(a) to \(b)"), (a, "\(Self.byHand)\(b) to \(a)"), (b, "\(Self.byHand)\(a) to \(b)")] {
            h.pass(minutes: 5)
            h.active = account
            h.subject.note(h.list)
            #expect(h.queue?.state == .paused && h.queue?.stopped?.text == text, "\(h.queue?.stopped?.text ?? "")")
            #expect(h.subject.change(.resume).exit == .switched)
        }
    }

    // spectra-scenario: account-queue / `switch-at` in a terminal while the queue runs / Gone back before the queue looked
    @Test func `A switch of switch-at that was taken back explains nothing any more`() {
        h.set()
        put(a, b, at: h.clock, confirmed: h.clock)
        h.pass(minutes: 5)
        h.subject.note(h.list)
        #expect(h.queue?.state == .running)
        h.pass(minutes: 5)
        h.active = b
        h.subject.note(h.list)
        #expect(h.queue?.stopped?.text == "\(Self.byHand)\(a) to \(b)")
    }

    // spectra-scenario: account-queue / `switch-at` in a terminal while the queue runs / After an attempt of the queue
    @Test func `A switch of switch-at that worked is not taken for an earlier attempt of the queue`() {
        h.set()
        h.behaviour = [.timesOut]
        _ = h.subject.answer(b)
        h.pass(minutes: 4)
        put(a, b, at: h.clock, confirmed: h.clock)
        h.active = b
        h.pass(minutes: 1)
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused && h.queue?.stopped?.text == "\(Self.bySwitchAt)\(a) to \(b)")
        #expect(h.history.map { $0.confirmed != nil } == [false, true] && h.notices.isEmpty)
    }

    @Test func `A paused queue does not say that it tries again`() {
        h.set()
        h.behaviour = [.fails]
        _ = h.subject.answer(b)
        #expect(h.subject.show().text.contains("is tried again"))
        #expect(h.subject.change(.pause).exit == .switched)
        #expect(h.switches.count == 1 && h.subject.show().text.contains("The last switch failed: ") && !h.subject.show().text.contains("tried again"), "\(h.subject.show().text)")
    }

    @Test func `A queue that comes back after a stop names switch-at`() {
        #expect(h.subject.change(.set([a, b, c], once: false)).exit == .switched)
        h.pass(minutes: 1)
        #expect(h.subject.change(.stop).exit == .switched)
        put(a, b, at: h.clock, confirmed: h.clock)
        h.active = b
        h.pass(minutes: 1)
        #expect(h.subject.change(.undo).exit == .switched)
        #expect(h.queue?.stopped?.text == "\(Self.bySwitchAt)\(a) to \(b)")
    }

    @Test(arguments: [(a, c), (c, b)])
    func `A switch of switch-at between other accounts does not explain the change`(from: String, to: String) {
        h.set()
        put(from, to, at: h.clock, confirmed: h.clock)
        h.pass(minutes: 1)
        h.active = b
        h.subject.note(h.list)
        #expect(h.queue?.stopped?.text == "\(Self.byHand)\(a) to \(b)")
    }

    // spectra-scenario: account-queue / `switch-at` in a terminal while the queue runs / A queue that goes round once
    @Test func `A queue that goes round once names switch-at, and a registered switch names the account`() {
        h.set { $0.once = true }
        put(a, b, at: h.clock, confirmed: h.clock)
        h.pass(minutes: 1)
        h.active = b
        h.subject.note(h.list)
        #expect(h.queue?.state == .ended && h.queue?.stopped?.text == "\(Self.bySwitchAt)\(a) to \(b)")

        let other = SwitchResultTests()
        other.h.set([a, b]) { $0.once = true; $0.rules.exact = true }
        other.put(a, b, at: other.h.clock, confirmed: other.h.clock)
        other.h.pass(minutes: 1)
        other.h.active = b
        other.h.subject.note(other.h.list)
        #expect(other.h.queue?.stopped?.text == "not switched: the active account is \(b), not \(a)")

        // Its own switch had worked, and only then `switch-at` has switched.
        let third = SwitchResultTests(), g = third.h
        g.set([a, b]) { $0.once = true; $0.rules.exact = true }
        g.used[a] = 99.5
        g.onMoment = { if $0 == .switched { g.readable = false } }
        g.subject.runStep()
        g.onMoment = { _ in }
        g.readable = true
        #expect(g.switches == [b] && g.queue?.state == .running)
        g.pass(minutes: 4)
        third.put(b, c, at: g.clock, confirmed: g.clock)
        g.active = c
        g.pass(minutes: 1)
        g.subject.note(g.list)
        #expect(g.queue?.stopped?.text == "\(Self.bySwitchAt)\(b) to \(c)")
    }

    // spectra-scenario: account-queue / `switch-at` in a terminal while the queue runs / Nobody knows the result
    @Test func `A switch of switch-at with an unknown result explains as one of the queue does`() {
        func text(after minutes: Double, seenBefore: Double? = nil) -> String? {
            let test = SwitchResultTests(), h = test.h
            h.set()
            test.put(a, b, at: h.clock, confirmed: nil)
            if let seenBefore { h.pass(minutes: seenBefore); h.subject.note(h.list) }
            h.pass(minutes: minutes - (seenBefore ?? 0))
            h.active = b
            h.subject.note(h.list)
            return h.queue?.stopped?.text
        }
        #expect(text(after: 9) == "\(Self.bySwitchAt)\(a) to \(b)")
        #expect(text(after: 11) == "\(b) is in use after a switch to it by `switch-at`, and nobody has seen the result of that")
        #expect(text(after: 11, seenBefore: 1) == "\(b) is in use after a switch to it by `switch-at`, and nobody has seen the result of that")
        #expect(text(after: 11, seenBefore: 3) == "\(b) is in use after a switch to it by `switch-at`, and nobody has seen the result of that")
        #expect(text(after: 14, seenBefore: 12) == "\(Self.byHand)\(a) to \(b)")
    }

    // MARK: - The target is listed without its organization

    /// b is in use, `cswap switch` to the first account works, and the list after it cannot be read.
    /// Then that account is listed without the organization that is known, so it can be another one.
    func unclearAfter(_ body: () -> Void) {
        h.keys = [aHome, b]
        h.active = b
        h.used = [aHome: 20, b: 96]
        h.onMoment = { if $0 == .switched { h.readable = false } }
        body()
        h.onMoment = { _ in }
        #expect(h.switches == [aHome] && h.history.last?.confirmed == h.clock)
        h.readable = true
        h.keys = [a, b]
        h.active = a
        h.used = [a: 20, b: 96]
        h.pass(minutes: 5)
    }

    /// Five days later both have a new week, and the first account is nearly used up.
    func daysLater() {
        h.pass(minutes: 5 * 1440)
        h.keys = [aHome, b]
        h.active = aHome
        h.used = [aHome: 99, b: 5]
        h.resets = [aHome: h.clock + 2 * 86400, b: h.clock + 6 * 86400]
        h.subject.runStep()
    }

    @Test func `A queue pauses when it is not certain that the target is in use`() {
        unclearAfter {
            h.set()
            #expect(h.subject.answer("1").exit == .switchFailed)
        }
        h.subject.note(h.list)
        #expect(h.queue?.state == .paused)
        daysLater()
        #expect(h.switches == [aHome])
    }

    @Test func `The background switch never goes back when it is not certain that the target is in use`() {
        unclearAfter {
            let named = SwitchAtOptions(from: "2", to: "1", at: 95, until: start + 6 * 86400, interval: 60, dryRun: false)
            #expect(h.subject.register(try! named.resolved(in: h.list).get()).exit == .switched)
        }
        h.subject.runStep()
        #expect(h.queue?.state == .ended)
        daysLater()
        #expect(h.switches == [aHome])
    }

    @Test func `switch-at in a terminal does not say that someone went from an account to itself`() {
        h.keys = [aHome, b]
        h.active = b
        h.used = [aHome: 20, b: 99]
        h.onMoment = {
            guard $0 == .listing else { return }
            h.readable = h.reads != 3
            if h.reads == 4 { h.keys = [a, b]; h.active = a }
        }
        let outcome = SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0 }, log: { lines.all.append($0) }, store: h.store)
            .run(SwitchAtOptions(from: "2", to: "1", at: 98, until: start + 86400, interval: 60, dryRun: false), limits: LimitErrorSearch(folder: h.logs.folder))
        #expect(outcome.exit == .activeChanged && !outcome.line.contains("by hand") && h.switches == [aHome], "\(outcome.line)")
    }

    // MARK: - switch-at in the background

    func register(until: Date) -> SwitchAtOutcome {
        h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: until, interval: 60, dryRun: false))
    }

    // spectra-scenario: switch-at / The Mac sleeps while it switches / Twenty minutes
    @Test func `The background switch survives a sleep`() {
        #expect(register(until: start + 86400).line.hasPrefix("registered: "))
        h.used[a] = 96
        h.onSwitch = { h.clock += 1200 }
        h.pass(minutes: 1)
        h.subject.runStep()
        let report = h.reports.take().joined()
        #expect(report.contains("switched: \(b) is now active") && !report.contains("not switched"), "\(report)")
    }

    // spectra-scenario: switch-at / The end time passes / Tried without a known result
    @Test func `The report says that the switch was tried and its result is not known`() {
        #expect(register(until: start + 600).line.hasPrefix("registered: "))
        h.used[a] = 96
        h.onMoment = { if $0 == .switched { h.readable = false } }
        h.pass(minutes: 1)
        h.behaviour = [.worksButTimesOut]
        h.subject.runStep()
        h.clock = start + 600
        h.subject.runStep()
        let report = h.reports.take().joined()
        #expect(report.contains("the switch to \(b) was tried at \(SwitchAt.timestamp(start + 60))") && report.contains("not known whether it worked"), "\(report)")
        #expect(!report.contains("not switched"))
    }

    // spectra-scenario: switch-at / The end time passes / Reported by cswap and not seen
    @Test func `A switch that cswap has reported counts although nobody could look after it`() {
        #expect(register(until: start + 600).line.hasPrefix("registered: "))
        h.used[a] = 96
        h.onMoment = { if $0 == .switched { h.readable = false } }
        h.pass(minutes: 1)
        h.subject.runStep()
        h.clock = start + 600
        h.subject.runStep()
        let report = h.reports.take().joined()
        #expect(report.contains("switched: cswap reported the switch to \(b) at \(SwitchAt.timestamp(start + 60)), but the accounts could not be read after it"), "\(report)")
        #expect(h.notices.map(\.to) == [b] && h.history.map(\.confirmed) == [start + 60])

        // The same in a terminal.
        let other = SwitchResultTests()
        other.h.used[a] = 99
        other.h.onMoment = { if $0 == .switched { other.h.readable = false } }
        var told: [SwitchNotice] = []
        let outcome = SwitchAt(reader: other.h.reader, switcher: AccountSwitcher(runner: other.h), now: { other.h.clock }, sleep: { other.h.clock += $0 }, log: { _ in }, store: other.h.store, announce: { told.append($0) })
            .run(SwitchAtOptions(from: a, to: b, at: 98, until: start + 600, interval: 60, dryRun: false), limits: LimitErrorSearch(folder: other.h.logs.folder))
        #expect(outcome.exit == .switched && outcome.line.contains("cswap reported the switch to \(b)") && told.count == 1 && other.h.switches == [b], "\(outcome)")
    }

    // spectra-scenario: account-queue / An attempt whose result nobody knows / The next one fails
    @Test func `A second attempt that fails gives the line of the first one back`() {
        h.set()
        h.behaviour = [.timesOut, .fails]
        #expect(h.subject.answer(b).exit == .switchFailed)
        let first = h.history
        #expect(first.count == 1 && first[0].confirmed == nil)
        h.pass(minutes: 5)
        #expect(h.subject.answer(b).exit == .switchFailed)
        #expect(h.history == first && h.switches == [b, b], "\(h.history)")
    }

    // spectra-scenario: account-queue / An attempt whose result nobody knows / Stopped three times
    @Test func `One that nobody has seen counts for the pause after three switches`() {
        h.set()
        for (to, back) in [(b, a), (c, a), (b, a)] {
            // The program is stopped right after cswap has switched, and someone goes back by hand.
            let stored = h.queue!
            h.active = to
            var queue = stored
            queue.attempt = Queue.Attempt(from: stored.inUse, to: AccountID(stored: to), at: h.clock, why: "the user agreed to it", by: .answer, toUsed: "5%", limits: LimitErrors())
            h.store.withLock(waiting: 1) { _ = h.store.save(queue); _ = h.store.put(SwitchRecord(queue.attempt!)) }
            h.active = back
            h.pass(minutes: 11)
            h.subject.note(h.list)
        }
        #expect(h.history.count == 3 && h.queue?.state == .paused && h.queue?.stopped?.text.contains("switch 3 times within an hour") == true, "\(String(describing: h.queue?.stopped))")
    }

    // spectra-scenario: account-reminders / Quota expires / Left, and then switched on by hand
    @Test func `The account that the queue has left is not told about after a switch by hand`() {
        h.resets = [a: start + 20 * 3600, b: start + 5 * 86400, c: start + 6 * 86400]
        h.set()
        h.remind(a, [], beforeReset: true)
        // cswap reports the switch, the list cannot be read, and then the user switches on.
        h.onMoment = { if $0 == .switched { h.readable = false } }
        _ = h.subject.answer(b)
        h.onMoment = { _ in }
        (h.readable, h.active) = (true, c)
        _ = h.subject.show()
        #expect(h.queue?.inUse.email == c && h.queue?.state == .paused && h.switches == [b])
        #expect(h.subject.change(.resume).exit == .switched)
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil)
    }

    // MARK: - What the queue learns from the history

    /// `switch-at` has switched between these accounts, and the user went back before anyone looked.
    func takenBack(from: String, to: String) {
        let attempt = Queue.Attempt(from: AccountID(from), to: AccountID(to), at: h.clock, why: "x", by: .switchAt, toUsed: "5%", limits: LimitErrors())
        h.store.withLock(waiting: 1) { _ = h.store.put(SwitchRecord(attempt).worked(h.clock)) }
    }

    // spectra-scenario: account-queue / Many switches / One of `switch-at` that was taken back
    @Test func `A switch of switch-at that was taken back pauses the queue when it is the third`() {
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        h.pass(minutes: 10)
        #expect(h.subject.answer(c).exit == .switched)
        h.pass(minutes: 10)
        takenBack(from: c, to: a)
        h.pass(minutes: 10)
        #expect(h.subject.answer(a).exit == .activeChanged && h.switches == [b, c])
        #expect(h.queue?.stopped?.text.contains("switch 3 times within an hour") == true)
        // The same three do not pause it again.
        #expect(h.subject.change(.resume).exit == .switched)
        h.pass(minutes: 5)
        h.subject.note(h.list)
        #expect(h.queue?.state == .running)
        #expect(h.subject.answer(a).line.contains("The queue is paused now"))
    }

    // spectra-scenario: account-queue / A started switch without a result / A new queue after it
    @Test(arguments: [3.0, 60, 1440], [QueueChange.set([a, b, c], once: false), .undo])
    func `A new queue knows a switch without a known result from the history`(minutes: Double, change: QueueChange) {
        h.set([b, a, c])
        h.behaviour = [.timesOut]
        #expect(h.subject.answer(b).exit == .switchFailed)
        #expect(h.subject.change(.stop).exit == .switched)
        #expect(h.subject.change(change).exit == .switched)
        h.active = b
        h.pass(minutes: minutes)
        h.subject.note(h.list)
        #expect(h.queue?.stopped?.text == "\(b) is in use after a switch to \(b) of which nobody has seen the result")
        #expect(h.history.map(\.confirmed) == [nil] && h.notices.isEmpty)
    }

    // spectra-scenario: account-queue / A started switch without a result / Reported, and then the queue was stopped
    @Test func `A queue that is brought back knows a switch that cswap reported`() {
        switchUnread()
        #expect(h.subject.change(.stop).exit == .switched)
        h.readable = true
        h.pass(minutes: 1)
        #expect(h.subject.change(.undo).exit == .switched)
        #expect(h.queue?.stopped?.text == "\(b) is in use after a switch to it that the queue made")
    }

    // spectra-scenario: account-queue / A started switch without a result / Seen once
    @Test(arguments: [false, true])
    func `A switch that was seen explains no later change`(isOfQueue: Bool) {
        h.set()
        if isOfQueue {
            h.behaviour = [.timesOut]
            #expect(h.subject.answer(b).exit == .switchFailed)
            #expect(h.subject.change(.stop).exit == .switched)
            #expect(h.subject.change(.set([a, b, c], once: false)).exit == .switched)
        } else {
            put(a, b, at: h.clock, confirmed: nil)
        }
        for (active, text) in [(b, isOfQueue ? "nobody has seen the result" : "`switch-at`"), (a, "by hand"), (b, "by hand")] {
            h.active = active
            h.pass(minutes: 1)
            h.subject.note(h.list)
            #expect(h.queue?.stopped?.text.contains(text) == true, "\(h.queue?.stopped?.text ?? "")")
            #expect(h.subject.change(.resume).exit == .switched)
        }
    }

    // spectra-scenario: account-queue / A started switch without a result / No active account in between
    @Test func `A look without an active account does not show the account from before`() {
        h.set()
        h.behaviour = [.timesOut]
        #expect(h.subject.answer(b).exit == .switchFailed)
        for (minute, active) in [(5.0, a), (12, nil), (14, b)] {
            h.active = active
            h.clock = start + minute * 60
            h.subject.note(h.list)
        }
        #expect(h.queue?.stopped?.text.contains("nobody has seen") == true, "\(h.queue?.stopped?.text ?? "")")
    }

    @Test func `A switch without a known result does not explain a third account`() {
        h.set()
        h.behaviour = [.timesOut]
        #expect(h.subject.answer(b).exit == .switchFailed)
        h.clock = start + 5 * 60
        h.subject.note(h.list)
        h.active = c
        h.pass(minutes: 1)
        h.subject.note(h.list)
        #expect(h.queue?.stopped?.text == "\(Self.byHand)\(a) to \(c)")
    }

    // spectra-scenario: account-queue / A started switch without a result / A look in between
    @Test(arguments: [(5.0, false), (11, true)])
    func `A change after a look is one by hand only when that look came after ten minutes`(looked: Double, isByHand: Bool) {
        h.set()
        h.behaviour = [.timesOut]
        #expect(h.subject.answer(b).exit == .switchFailed)
        h.clock = start + looked * 60
        h.subject.note(h.list)
        h.active = b
        h.clock = start + 20 * 60
        h.subject.note(h.list)
        let text = h.queue?.stopped?.text ?? ""
        #expect(text.contains("by hand") == isByHand && text.contains("nobody has seen") == !isByHand, "\(text)")
    }

    // MARK: - switch-at in a terminal

    /// The list cannot be read right after the switch. `then` runs before the next read.
    func watch(_ behaviour: QueueHarness.Behaviour, then change: @escaping () -> Void) -> SwitchAtOutcome {
        h.used[a] = 99
        h.behaviour = [behaviour]
        h.onMoment = {
            guard $0 == .listing else { return }
            h.readable = h.reads != 3
            if h.reads == 4 { change() }
        }
        return SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0 }, log: { lines.all.append($0) }, store: h.store)
            .run(SwitchAtOptions(from: a, to: b, at: 98, until: start + 86400, interval: 60, dryRun: false), limits: LimitErrorSearch(folder: h.logs.folder))
    }

    // spectra-scenario: switch-at / Someone goes back by hand after the switch / Back to the first account
    @Test func `switch-at does not switch again after someone went back`() {
        let outcome = watch(.works) { h.active = a }
        #expect(outcome.exit == .activeChanged && outcome.line.contains("changed by hand, from \(b) to \(a)"), "\(outcome.line)")
        #expect(h.switches == [b] && h.history.count == 1 && h.history[0].confirmed == start)
    }

    // spectra-scenario: switch-at / The history / Seen after an hour
    @Test func `The line is complete although the result was seen after an hour`() {
        #expect(watch(.works) { h.clock += 3600 }.exit == .switched)
        #expect(h.history.count == 1 && h.history[0].confirmed == start && !h.history[0].why.contains("not known"))
    }

    // spectra-scenario: switch-at / The history / Nobody knew the result
    @Test func `After an hour without a result it says that nobody knows it`() {
        let outcome = watch(.worksButTimesOut) { h.clock += 3600 }
        #expect(outcome.exit == .switched && (lines.all + [outcome.line]).contains { $0.contains("not known whether") }, "\(outcome.line)")
        #expect(h.history.count == 1 && h.history[0].confirmed == nil && h.history[0].why.contains("not known"))
    }
}
