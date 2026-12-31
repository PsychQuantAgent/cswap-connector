import Foundation
import Testing
@testable import CswapCore

/// Switches after an answer. cswap is a fake; no test may ever use the real one.
struct QueueSwitchTests {
    let h = QueueHarness()

    // spectra-scenario: account-queue / The user agreed / One switch
    @Test func `One switch, one line of history, one notice`() {
        h.used[a] = 85
        h.set()
        let outcome = h.subject.answer(b)
        #expect(outcome.exit == .switched)
        #expect(outcome.line == "switched: \(b) is in use now; all running sessions go on with it")
        #expect(h.switches == [b])
        #expect(h.queue?.inUse.stored == b && h.queue?.emails == [a, b, c] && h.queue?.attempt == nil)
        #expect(h.history.map(\.from.stored) == [a] && h.history.map(\.to.stored) == [b] && h.history.map(\.by) == [.answer])
        #expect(h.notices.map(\.to) == [b] && h.notices.map(\.from) == [a] && h.notices.map(\.toUsed) == ["40%"])
    }

    // spectra-scenario: account-queue / The user agreed / A full account is refused
    @Test func `An account that is full or unknown is refused`() {
        h.used[c] = 99
        h.used[b] = nil as Double?
        h.set()
        let full = h.subject.answer(c)
        #expect(full.exit == .targetUnavailable && full.line == "not switched: \(c) has used 99%")
        let unknown = h.subject.answer(b)
        #expect(unknown.exit == .targetUnavailable && unknown.line.contains("unknown"))
        #expect(h.switches.isEmpty && h.queue?.inUse.stored == a)
    }

    @Test func `The user may take an account that the queue does not offer`() {
        h.used[b] = 94
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
    }

    // spectra-scenario: account-queue / The user names an account that is not offered / A queue that waits takes it
    @Test func `A queue that waits takes the account that the user names, up to 99 percent`() {
        h.used = [a: 50, b: 98.5, c: 65]
        h.set { $0.rules.leaveAt = 60 }
        #expect(h.queue?.next(h.clock) == nil)
        #expect(h.subject.answer(c).exit == .switched)
        h.pass(minutes: 4)
        #expect(h.subject.answer(b).exit == .switched && h.switches == [c, b])
        // It was taken with this usage, so there is nothing to ask.
        h.pass(minutes: 11)
        #expect(h.breakLine() == nil)
    }

    // spectra-scenario: account-queue / The user names an account that is not offered / A queue that goes on refuses it
    @Test func `A queue that goes on refuses an account that it would leave again by itself`() {
        h.used[b] = 98
        h.set { $0.rules.goOnWithoutAnswer = true }
        let outcome = h.subject.answer(b)
        #expect(outcome.exit == .targetUnavailable && outcome.line == "not switched: \(b) has used 98%, and the queue would leave it again by itself, because it leaves an account at 98%")
        #expect(h.switches.isEmpty && h.queue?.inUse.stored == a)
        h.used[b] = 97
        #expect(h.subject.answer(b).exit == .switched)
    }

    @Test func `Other refusals`() {
        #expect(h.subject.answer(b).exit == .badArguments)
        #expect(!FileManager.default.fileExists(atPath: h.store.folder.path))
        h.set([a, b])
        #expect(h.subject.answer(c).exit == .badArguments)
        #expect(h.subject.answer(a).exit == .activeChanged)
        h.readable = false
        #expect(h.subject.answer(b).exit == .cannotRead)
        h.readable = true
        h.active = c
        let paused = h.subject.answer(b)
        #expect(paused.exit == .activeChanged && paused.line.contains("changed by hand"))
        #expect(h.queue?.state == .paused)
        #expect(h.switches.isEmpty)
    }

    // spectra-scenario: account-queue / Shortly after a switch / Two minutes later
    @Test func `Within three minutes of a switch the next one is refused`() {
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        h.pass(minutes: 2)
        let refused = h.subject.answer(c)
        #expect(refused.exit == .switchFailed)
        #expect(refused.line.contains("possible from \(QueueText.format(start + 180, "HH:mm"))"))
        h.pass(minutes: 1)
        #expect(h.subject.answer(c).exit == .switched)
        #expect(h.switches == [b, c])
    }

    // spectra-scenario: account-queue / Many switches / The third within an hour
    @Test func `The third switch within an hour is made, and then the queue is paused`() {
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        h.pass(minutes: 20)
        #expect(h.subject.answer(c).exit == .switched)
        h.pass(minutes: 20)
        let third = h.subject.answer(a)
        #expect(third.exit == .switched && third.line.contains("The queue is paused now"))
        #expect(h.queue?.state == .paused && h.active == a)
        h.pass(minutes: 10)
        #expect(h.subject.answer(b).exit == .activeChanged)
        #expect(h.subject.change(.resume).exit == .switched)
        #expect(h.subject.answer(b).line.contains("The queue is paused now"), "it is the fourth within an hour")
        #expect(h.queue?.switches.count == 4)
    }

    // spectra-scenario: account-queue / Another queue / Stopped and set again
    @Test func `A new queue still counts the switches before it`() {
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        h.pass(minutes: 20)
        #expect(h.subject.answer(c).exit == .switched)
        h.pass(minutes: 1)
        #expect(h.subject.change(.stop).exit == .switched && h.store.read() == .none)
        #expect(h.subject.change(.set([a, b, c], once: false)).exit == .switched)
        #expect(h.queue?.switches.count == 2)
        h.pass(minutes: 1)
        #expect(h.subject.answer(a).line.contains("less than 3 minutes ago"))
        h.pass(minutes: 2)
        #expect(h.subject.answer(a).line.contains("The queue is paused now"))
    }

    @Test func `Set over a queue that exists keeps its switches`() {
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        h.pass(minutes: 1)
        #expect(h.subject.change(.set([c, b, a], once: false)).exit == .switched)
        #expect(h.queue?.switches == [start])
        h.pass(minutes: 1)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago") && h.active == b)
    }

    @Test func `A switch in advance counts the switches before it, and they are forgotten after an hour`() {
        func register(_ from: String, _ to: String) -> SwitchAtOutcome {
            h.subject.register(SwitchAtOptions(from: from, to: to, at: 95, until: h.clock + 86400, interval: 60, dryRun: false))
        }
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        #expect(h.subject.change(.stop).exit == .switched)
        h.used[b] = 96
        h.pass(minutes: 1)
        #expect(register(b, c).line.hasPrefix("registered: "), "too early to switch at once")
        #expect(h.numbers.count == 1)
        #expect(h.subject.cancel().exit == .switched)
        h.pass(minutes: 70)
        #expect(register(b, c).line.hasPrefix("ended at once: "))
        #expect(h.queue?.switches == [h.clock])
    }

    // spectra-scenario: account-queue / Stopped in the middle / The switch had worked
    // spectra-scenario: switch-notice / A crash during a switch of the queue / The notice comes with the next look
    @Test func `A switch that a crash cut off is found by the next look`() {
        h.set([a, b, c]) { queue in
            queue.attempt = .init(from: AccountID(a), to: AccountID(b), at: start, why: "x", by: .answer, toUsed: "40%", limits: LimitErrors())
        }
        h.store.put(SwitchRecord(h.queue!.attempt!))
        h.active = b
        h.pass(minutes: 1)
        h.subject.note(h.list)
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == b)
        #expect(h.history.map(\.to.stored) == [b] && h.history.map(\.at) == [start])
        #expect(h.notices.map(\.at) == [start] && h.switches.isEmpty)
        h.subject.note(h.list)
        #expect(h.history.count == 1)
    }

    @Test func `What is stored while cswap runs says that a switch was started`() {
        h.set()
        nonisolated(unsafe) var during: Queue?
        h.onSwitch = { during = h.queue }
        _ = h.subject.answer(b)
        #expect(during?.attempt?.to.stored == b && during?.inUse.stored == a)
    }

    @Test func `A switch that may still be running blocks another one for two minutes`() {
        h.behaviour = [.timesOut]
        h.set()
        let first = h.subject.answer(b)
        #expect(first.exit == .switchFailed && first.line.hasPrefix("it is not known whether"))
        #expect(h.subject.answer(c).line.contains("may still be running"))
        h.pass(minutes: 3)
        #expect(h.subject.answer(c).exit == .switched)
        #expect(h.switches == [b, c])
    }

    @Test func `A switch that works although cswap gave no answer counts`() {
        h.behaviour = [.worksButTimesOut]
        h.set()
        #expect(h.subject.answer(b).exit == .switched)
        #expect(h.history.count == 1 && h.queue?.inUse.stored == b)
    }

    @Test func `A switch that fails leaves the queue as it is`() {
        h.behaviour = [.fails]
        h.set()
        let outcome = h.subject.answer(b)
        #expect(outcome.exit == .switchFailed && outcome.line.contains("Keychain locked"))
        #expect(h.queue?.inUse.stored == a && h.queue?.state == .running && h.history.isEmpty && h.notices.isEmpty)
        #expect(h.subject.answer(b).exit == .switched)
    }

    // spectra-scenario: account-queue / Once / Two accounts, one switch
    @Test func `A queue that goes round once ends at its last account`() {
        h.set([a, b]) { $0.once = true }
        let outcome = h.subject.answer(b)
        #expect(outcome.line.contains("has ended"))
        #expect(h.queue?.state == .ended && h.queue?.emails == [b])
        #expect(h.reports.take().joined().contains("the queue of \(b) that goes round once ended"))
        #expect(h.breakLine() == nil)
    }
}
