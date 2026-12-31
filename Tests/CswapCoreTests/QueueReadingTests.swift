import Foundation
import Testing
@testable import CswapCore

/// Nothing is decided by an account list that is older than the queue, or that leaves something open.
struct QueueReadingTests {
    let h = QueueHarness()

    // spectra-scenario: account-queue / The queue changes during a read / A switch while the queue is shown
    @Test func `A list from before a switch is not applied after it`() {
        h.set()
        h.pass(minutes: 6)
        h.onRead = { #expect(h.subject.answer(b).exit == .switched) }
        let text = h.subject.show().text
        #expect(h.queue?.state == .running && h.queue?.inUse.stored == b)
        #expect(text.contains("> 2. \(b)") && !text.contains("PAUSED"))
    }

    // spectra-scenario: switch-at / Changed between the check and the registration / Switched by hand
    @Test func `A registration looks at the accounts again before it switches`() {
        h.used[a] = 96
        h.active = c
        let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false)
        #expect(h.subject.register(options).line == "ended at once: not switched: the active account is \(c), not \(a)")
        #expect(h.switches.isEmpty)
        h.readable = false
        #expect(h.subject.register(options).exit == .cannotRead && !h.agent.isRegistered)
    }

    // spectra-scenario: account-queue / The real limit / The accounts cannot be read again
    @Test func `Without a second list after the logs nothing is switched`() {
        h.used[a] = 100
        h.set { $0.rules.goOnWithoutAnswer = true; $0.rules.leaveAt = 100; $0.inUseSince = start - 3600 }
        h.stop(a)
        h.onRead = { h.readable = false }
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty && h.reads == 2)
        h.readable = true
        h.pass(minutes: 2)
        #expect(!h.subject.step() && h.switches == [b])
    }

    // spectra-scenario: account-queue / No active account / The user agreed
    @Test func `Without an active account the user's switch is not made`() {
        h.set()
        h.active = nil
        let outcome = h.subject.answer(b)
        #expect(outcome.exit == .activeChanged && outcome.line == "not switched: cswap reports no active account, so it is not known which one would be left")
        #expect(h.switches.isEmpty && h.queue?.state == .running)
    }

    // spectra-scenario: switch-at / Target becomes readable / In the background too
    @Test func `One switch in the background waits for a usable reading of its target`() {
        h.used[a] = 96
        h.five[b] = (100, start - 60)
        let options = SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false)
        #expect(h.subject.register(options).line.hasPrefix("registered: "))
        #expect(h.switches.isEmpty)
        h.five[b] = nil
        h.pass(minutes: 2)
        h.subject.runStep()
        #expect(h.switches == [b])
    }

    // MARK: - How often, and once more

    // spectra-scenario: account-queue / cswap fails while a question is due / Half an hour of breaks
    @Test func `While cswap fails the hooks read it three times in half an hour`() {
        h.used[a] = 81
        h.set { $0.rules.goOnWithoutAnswer = true; $0.readAt = start - 3600 }
        h.readable = false
        var reads = 0
        for _ in 0..<15 {
            let before = h.reads
            #expect(h.breakLine() == nil)
            reads += h.reads - before
            _ = h.subject.step()
            h.pass(minutes: 2)
        }
        #expect(reads == 3)
    }

    // spectra-scenario: account-queue / A switch has an open result / Due at once
    @Test func `After a switch with an open result the next break reads once`() {
        h.set()
        h.onMoment = { if $0 == .switched { h.readable = false } }
        #expect(h.subject.answer(b).line.hasPrefix("it is not known whether"))
        h.readable = true
        let before = h.reads
        #expect(h.breakLine() == nil && h.reads == before + 1)
        #expect(h.queue?.inUse.stored == b && h.queue?.state == .running)
        #expect(h.breakLine() == nil && h.reads == before + 1)
    }

    // spectra-scenario: account-queue / The result of a switch is open / Named at once
    @Test func `The queue is read again for an open result, however fresh it is`() {
        h.set()
        h.onMoment = { if $0 == .switched { h.readable = false } }
        _ = h.subject.answer(b)
        h.readable = true
        #expect(h.subject.show().text.contains("> 2. \(b)"))
        let before = h.reads
        _ = h.subject.show()
        #expect(h.reads == before)
    }

    /// Fails the first `count` reads from now on.
    func failing(_ count: Int, _ h: QueueHarness) {
        let last = h.reads + count
        h.onMoment = { if $0 == .listing { h.readable = h.reads > last } }
    }

    // spectra-scenario: account-queue / The first read fails / One slow answer
    @Test func `The user's switch tries the first read twice`() {
        h.set()
        failing(1, h)
        #expect(h.subject.answer(b).exit == .switched && h.switches == [b])
        h.pass(minutes: 4)
        failing(2, h)
        let outcome = h.subject.answer(c)
        #expect(outcome.exit == .cannotRead && outcome.line.contains("the same yes can be given again") && h.switches == [b])
    }

    // spectra-scenario: account-queue / The first read of a change fails / One slow answer to a change
    @Test func `A change that needs the accounts tries the first read twice`() {
        failing(1, h)
        #expect(h.subject.run(["set", a, b]).exit == .switched)
        for change in [["set", b, a], ["add", c], ["resume"]] {
            failing(2, h)
            let before = h.queue, outcome = h.subject.run(change)
            #expect(outcome.exit == .cannotRead && outcome.line.contains("the same yes can be given again") && h.queue == before)
            failing(1, h)
            #expect(h.subject.run(change).exit == .switched)
        }
    }

    // MARK: - The rule

    func state(_ percent: Double, _ row: Row, _ errors: LimitErrors? = nil) -> LeaveRule.State {
        LeaveRule(percent: percent, exact: true).state(accounts(listJSON(active: a, [row])).first, errors: errors, start)
    }

    // spectra-scenario: switch-at / The 5-hour window resets soon / Its reset is not known
    @Test func `A 5-hour window without a reset time is no reason to leave`() {
        #expect(state(95, Row(email: a, five: 99, seven: 40, fiveResets: "")) == .notMet)
        #expect(state(95, Row(email: a, five: 99, seven: 40)) == .met(.usage))
    }

    // spectra-scenario: switch-at / The error of another window / The 5-hour limit
    @Test func `A limit error counts only for the window that needs it`() {
        let soon = start + 1800
        let row = Row(email: a, five: 100, seven: 99, fiveResets: SwitchAt.timestamp(soon))
        #expect(state(100, row, LimitErrors(session: [soon])) == .limitNotReached)
        #expect(state(100, row, LimitErrors(weekly: [AccountsBlock.parseDate(weeklyReset)!])) == .met(.limit))
    }
}
