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

    // spectra-scenario: switch-at / Unknown usage of the target / In the background too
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

    // MARK: - The rule

    func state(_ percent: Double, _ row: Row, _ errors: LimitErrors? = nil) -> LeaveRule.State {
        LeaveRule(percent: percent, exact: true).state(accounts(listJSON(active: a, [row])).first, errors: errors, start)
    }

    // spectra-scenario: switch-at / A 5-hour window that resets soon / Its reset is not known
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
