import Foundation
import Testing
@testable import CswapCore

/// The routes R1 to R10 of issue 16, each for both rule sets. a is in use, b is next, c is last.
struct PlanRoutesTests {
    let h = PlanHarness()
    static let sets = PlanRules.allCases

    func plan(_ rules: PlanRules, b afterB: AfterReset? = nil, c afterC: AfterReset? = nil, until: Date = planEnd, interval: TimeInterval = 600, first: LeaveCondition? = nil) -> SwitchPlan {
        SwitchPlan(steps: [
            .init(email: a, leave: first ?? rules.leave), .init(email: b, leave: rules.leave, afterReset: afterB),
            .init(email: c, leave: rules.leave, afterReset: afterC),
        ], until: until, interval: interval)
    }

    func hours(_ value: Double) -> Date { start + value * 3600 }

    /// Someone switches back to a, which ends the plan.
    func endByHand(_ hours: Double) { if h.at(hours) { h.active = a } }

    /// a resets at `hours`, and cswap then shows a new, empty window.
    func resetA(at hours: Double) {
        if h.at(hours) { h.used[0] = 0; h.resets[a] = self.hours(hours + 7 * 24) }
    }

    @Test(arguments: sets)
    func `R1 The limit before the reset gives one switch, and the reset then changes nothing`(rules: PlanRules) {
        h.resets[a] = hours(5)
        h.beforeRead = { [h] in
            if h.at(1) { h.used[0] = 99 }
            if h.at(2) { h.used[0] = 100; h.stop(a) }
            resetA(at: 5)
            endByHand(8)
        }
        let progress = h.resume(plan(rules))
        #expect(progress.switches.map(\.to) == [b])
        // At 99% only "use what expires first" leaves; "use everything up" goes on until the limit stops a request.
        #expect(progress.switches.map(\.startedAt) == [hours(rules == .everything ? 2 : 1)])
        #expect(progress.ended?.reason == .switchedByHand(a))
    }

    @Test(arguments: sets)
    func `R2 The reset below the limit gives a switch at that time`(rules: PlanRules) {
        h.resets[a] = start + 3 * 3600 + 17
        h.beforeRead = { [h] in
            if h.clock >= start + 3 * 3600 + 17 { h.used[0] = 0; h.resets[a] = hours(171) }
            endByHand(8)
        }
        let progress = h.resume(plan(rules))
        #expect(progress.switches.map(\.startedAt) == [start + 3 * 3600 + 17])
        #expect(progress.switches.map(\.to) == [b])
    }

    @Test(arguments: [LeaveCondition.usage(95), .time(start + 6 * 3600)])
    func `R2 With a condition of its own an account stays at its reset`(leave: LeaveCondition) {
        h.resets[a] = hours(3)
        h.beforeRead = { [h] in
            resetA(at: 3)
            if h.at(6) { h.used[0] = 95 }
            endByHand(8)
        }
        #expect(h.resume(plan(.expiringFirst, first: leave)).switches.map(\.startedAt) == [hours(6)])
    }

    @Test func `R2 With 100 percent given an account stays at its reset, until its limit stops a request`() {
        h.resets[a] = hours(3)
        h.used[0] = 100
        h.beforeRead = { [h] in
            resetA(at: 3)
            if h.at(6) { h.used[0] = 100 }
            if h.at(7) { h.stop(a) }
            endByHand(8)
        }
        #expect(h.resume(plan(.expiringFirst, first: .usage(100))).switches.map(\.startedAt) == [hours(7)])
    }

    @Test(arguments: [99.5, 100])
    func `R5 An account at 99 percent is full, also with a higher percentage given`(given: Double) {
        let plan = SwitchPlan(steps: [.init(email: a, leave: .usage(100)), .init(email: b, leave: .usage(given)), .init(email: c, leave: .standard)],
                              until: planEnd, interval: 60)
        h.used = [100, 99, 5]
        h.stop(a)
        h.beforeRead = { [h] in if h.at(1) { h.used[2] = 100 } }
        let switches = h.resume(plan).switches
        #expect(switches.first?.to == c)
        #expect(switches.first?.skipped == [SkippedAccount(email: b, reason: "full at 99%")])
    }

    @Test(arguments: sets, [PlanHarness.SwitchBehaviour.works, .worksButTimesOut])
    func `R8 An account that resets while the switch to it runs is not left again at once`(rules: PlanRules, behaviour: PlanHarness.SwitchBehaviour) {
        let reset = start + 2 * 3600 + 5
        h.resets[b] = reset
        h.switchTakes = 10
        h.behaviour = [behaviour]
        h.beforeRead = { [h] in
            if h.at(2) { h.used[0] = 100; h.stop(a) }
            if h.clock >= reset { h.used[1] = 0; h.resets[b] = reset + 7 * 86400 }
            endByHand(8)
        }
        let progress = h.resume(plan(rules))
        #expect(h.switchTimes == [hours(2)])
        #expect(progress.switches.map(\.to) == [b])
    }

    @Test(arguments: sets)
    func `R3 A manual switch to the next account ends the plan`(rules: PlanRules) {
        h.beforeRead = { [h] in if h.at(1) { h.active = b } }
        #expect(h.resume(plan(rules)).ended == .init(reason: .switchedByHand(b), at: hours(1)))
        #expect(h.switches.isEmpty)
    }

    @Test(arguments: sets)
    func `R4 A manual switch to another account ends the plan without switching back`(rules: PlanRules) {
        h.beforeRead = { [h] in if h.at(1) { h.active = c } }
        #expect(h.resume(plan(rules)).ended == .init(reason: .switchedByHand(c), at: hours(1)))
        #expect(h.switches.isEmpty)
    }

    /// Also with "use everything up" a target is full from 99%.
    @Test(arguments: sets)
    func `R5 A full next account is passed over`(rules: PlanRules) {
        h.used = [100, 99, 5]
        h.stop(a)
        h.beforeRead = { endByHand(1) }
        let progress = h.resume(plan(rules))
        #expect(progress.switches.map(\.to) == [c])
        #expect(progress.switches.first?.skipped == [SkippedAccount(email: b, reason: "full at 99%")])
    }

    @Test(arguments: sets)
    func `R5 With every account full it stays, also at the reset, until one is free`(rules: PlanRules) {
        h.used = [50, 100, 100]
        h.resets = [a: hours(3), b: hours(5)]
        h.beforeRead = { [h] in
            resetA(at: 3)
            if h.at(5) { h.used[1] = 0; h.resets[b] = hours(173) }
            endByHand(8)
        }
        let progress = h.resume(plan(rules))
        #expect(progress.switches.map(\.to) == [b])
        #expect(progress.switches.map(\.startedAt) == [hours(5)])
    }

    @Test(arguments: sets)
    func `R6 An unreadable next account is passed over, or waited for`(rules: PlanRules) {
        h.used = [100, nil, 5]
        h.stop(a)
        h.beforeRead = { endByHand(1) }
        #expect(h.resume(plan(rules)).switches.map(\.to) == [c])

        let waiting = PlanHarness()
        waiting.used = [100, nil, nil]
        waiting.stop(a)
        waiting.beforeRead = { if waiting.at(1) { waiting.used[1] = 5 }; if waiting.at(2) { waiting.active = a } }
        let progress = waiting.resume(plan(rules))
        #expect(progress.switches.map(\.to) == [b])
        #expect(progress.switches.map(\.startedAt) == [hours(1)])
    }

    @Test(arguments: sets)
    func `R7 A reset while cswap cannot be read counts at the next reading`(rules: PlanRules) {
        h.resets[a] = hours(3)
        h.beforeRead = { [h] in
            h.readable = !h.at(2) || h.at(4)
            resetA(at: 3)
            endByHand(8)
        }
        #expect(h.resume(plan(rules)).switches.map(\.startedAt) == [hours(4)])
    }

    @Test(arguments: sets)
    func `R7 A reset while the Mac sleeps counts at the next reading`(rules: PlanRules) {
        h.resets[a] = hours(3)
        nonisolated(unsafe) var slept = false
        h.beforeRead = { [h] in
            if h.at(2), !slept { slept = true; h.clock = hours(9) }
            resetA(at: 3)
            endByHand(12)
        }
        #expect(h.resume(plan(rules)).switches.map(\.startedAt) == [hours(9)])
    }

    @Test(arguments: sets)
    func `R7 A reset during a restart counts from the stored time`(rules: PlanRules) {
        let plan = plan(rules)
        h.resets[a] = hours(3)
        h.store.save(PlanProgress(plan: plan, startedAt: start).noting(accounts(planUsage(active: a, [50, 5, 5], resets: [a: hours(3)])), now: start))
        h.clock = hours(4)
        h.beforeRead = { resetA(at: 3); endByHand(5) }
        #expect(h.resume(plan).switches.map(\.startedAt) == [hours(4)])
    }

    @Test(arguments: sets)
    func `The reset time of an account can become known later`(rules: PlanRules) {
        h.resets[a] = .some(nil)
        h.beforeRead = { [h] in
            if h.at(1) { h.resets[a] = hours(3) }
            resetA(at: 3)
            endByHand(8)
        }
        #expect(h.resume(plan(rules)).switches.map(\.startedAt) == [hours(3)])
    }

    /// b resets at 2 h, before its turn at 3 h, when a resets.
    func beforeItsTurn(_ plan: SwitchPlan, sleeping: Bool = false) -> PlanProgress {
        h.resets = [a: hours(3), b: hours(2), c: hours(30)]
        nonisolated(unsafe) var slept = false
        h.beforeRead = { [h] in
            if sleeping, h.at(1), !slept { slept = true; h.clock = hours(9) }
            if h.at(2) { h.used[1] = 0; h.resets[b] = hours(170) }
            resetA(at: 3)
            endByHand(12)
        }
        return h.resume(plan)
    }

    @Test(arguments: sets, [false, true])
    func `R8 An account that the user moves to the end after its reset comes last`(rules: PlanRules, sleeping: Bool) {
        #expect(beforeItsTurn(plan(rules, b: .end), sleeping: sleeping).switches.map(\.to) == [c])
        #expect(h.switchTimes == [hours(sleeping ? 9 : 3)])
        #expect(h.questions.isEmpty)
    }

    @Test(arguments: sets, [false, true])
    func `R8 An account that keeps its place is taken next, without a question`(rules: PlanRules, sleeping: Bool) {
        #expect(beforeItsTurn(plan(rules, b: .keep), sleeping: sleeping).switches.map(\.to) == [b])
        #expect(h.questions.isEmpty)
    }

    @Test(arguments: sets)
    func `R8 Without a choice the confirmed order goes on, and the question is asked once`(rules: PlanRules) {
        #expect(beforeItsTurn(plan(rules)).switches.map(\.to) == [b])
        #expect(h.questions.count == 1)
        let reset = SwitchAt.timestamp(hours(2)), left = SwitchAt.timestamp(hours(30))
        #expect(h.questions.first == """
        cswap plan question: as of \(reset), these accounts of the running plan have reset before their turn: b@example.com (\(reset)). Another order of the accounts can save more quota.
        confirmed order: a@example.com, b@example.com, c@example.com
          c@example.com: up to 95% is lost at its reset \(left), unless a@example.com and b@example.com (150% left) are left before it
        soonest reset first: a@example.com, c@example.com, b@example.com
          nothing is known to be lost
        """)
    }

    @Test(arguments: sets)
    func `R9 A failed switch is tried again at growing intervals`(rules: PlanRules) {
        h.resets[a] = hours(3)
        h.behaviour = [.fails, .fails, .fails]
        h.beforeRead = { resetA(at: 3); endByHand(4) }
        #expect(h.resume(plan(rules, interval: 60)).switches.map(\.to) == [b])
        #expect(h.switchTimes == [0, 1, 3, 8].map { hours(3) + $0 * 60 })
    }

    @Test(arguments: sets)
    func `R10 The end time ends the plan without a switch, also at a reset`(rules: PlanRules) {
        h.resets[a] = hours(3)
        h.beforeRead = { resetA(at: 3) }
        let progress = h.resume(plan(rules, until: hours(3)))
        #expect(progress.ended == .init(reason: .deadline, at: hours(3)))
        #expect(h.switches.isEmpty)
    }

    // MARK: - More about resets

    @Test func `Each account is left at the reset of its own time in use`() {
        // b resets before its turn. That reset does not count for it; its next one does.
        h.resets = [a: hours(3), b: hours(2)]
        h.beforeRead = { [h] in
            if h.at(2) { h.resets[b] = hours(10) }
            resetA(at: 3)
            if h.at(10) { h.resets[b] = hours(178) }
        }
        let progress = h.resume(plan(.expiringFirst, b: .keep))
        #expect(progress.switches.map(\.startedAt) == [hours(3), hours(10)])
        #expect(progress.switches.map(\.to) == [b, c])
    }

    @Test func `A reset time that moves before it has passed is followed`() {
        h.resets[a] = hours(3)
        h.beforeRead = { [h] in
            if h.at(1) { h.resets[a] = hours(5) }
            if h.at(5) { h.resets[a] = hours(173) }
            endByHand(8)
        }
        #expect(h.resume(plan(.expiringFirst)).switches.map(\.startedAt) == [hours(5)])
    }

    @Test func `Accounts at the end follow the order of their resets`() {
        let plan = SwitchPlan(steps: [.init(email: a, leave: .standard), .init(email: b, leave: .standard, afterReset: .end), .init(email: c, leave: .standard, afterReset: .end)],
                              until: planEnd, interval: 60)
        let progress = PlanProgress(plan: plan, startedAt: start)
            .noting(accounts(planUsage(active: a, [5, 5, 5], resets: [b: hours(4), c: hours(2)])), now: start)
        #expect(progress.queue(hours(1)).map(\.email) == [b, c])
        #expect(progress.queue(hours(3)).map(\.email) == [b, c])
        #expect(progress.queue(hours(4)).map(\.email) == [c, b])
    }
}
