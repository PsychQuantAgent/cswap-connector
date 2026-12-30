import Foundation
import Testing
@testable import CswapCore

/// What the user is shown before agreeing: accounts that reset before their turn, what an order can lose, and the routes.
struct PlanProposalTests {
    func hours(_ value: Double) -> Date { start + value * 3600 }

    func steps(_ rules: PlanRules = .expiringFirst, _ order: [String] = [a, b, c]) -> [SwitchPlan.Step] {
        order.map { SwitchPlan.Step(email: $0, leave: rules.leave) }
    }

    func outlook(_ steps: [SwitchPlan.Step], _ used: [Double?], _ resets: [String: Date?], leavesNow: Bool = false, until: Date = planEnd) -> PlanOutlook {
        PlanOutlook(steps, accounts(planUsage(active: a, used, resets: resets)), leavesNow: leavesNow, now: start, until: until)
    }

    // MARK: - Outlook

    @Test func `An order by the soonest reset loses nothing`() {
        let order = outlook(steps(), [50, 20, 5], [a: hours(3), b: hours(10), c: hours(30)])
        #expect(order.risks.isEmpty)
        #expect(order.lossLines == ["nothing is known to be lost"])
    }

    @Test func `An account that resets while an earlier one is used can lose what it has left`() {
        let order = outlook(steps(), [50, 20, 5], [a: hours(20), b: hours(10), c: hours(30)])
        #expect(order.risks == [
            .init(email: b, reset: hours(10), left: 80, ahead: [a], leftAhead: 50, isFull: false),
            // b is used after its reset, so it has 100% again and lasts past the reset of c.
            .init(email: c, reset: hours(30), left: 95, ahead: [a, b], leftAhead: 150, isFull: false),
        ])
        #expect(order.lost == 175)
    }

    @Test func `Two resets at the same time count as a risk`() {
        #expect(outlook(steps(), [50, 20, 5], [a: hours(10), b: hours(10), c: hours(30)]).risks.first?.email == b)
    }

    @Test func `A reset after the end of the plan is no risk`() {
        #expect(outlook(steps(), [50, 20, 5], [a: hours(20), b: hours(10), c: hours(30)], until: hours(9)).risks.isEmpty)
    }

    @Test func `When the account in use is left now, the next one is taken in time`() {
        #expect(outlook(steps(), [99, 20, 5], [a: hours(20), b: hours(10), c: hours(30)], leavesNow: true).risks.isEmpty)
    }

    @Test func `A full account resets before its turn and loses nothing`() throws {
        let risk = try #require(outlook(steps(), [50, 99, 5], [a: hours(3), b: hours(10), c: hours(30)]).risks.first)
        #expect(risk.email == b && risk.isFull && risk.reset == hours(10))
        #expect(risk.ahead == [a, c])
        // 1% is left up to 100%.
        #expect(risk.left == 1)
    }

    @Test func `An account that is left at a usage of its own may be used past its reset`() {
        var order = steps()
        order[0] = .init(email: a, leave: .usage(95))
        #expect(outlook(order, [50, 20, 5], [a: hours(3), b: hours(10), c: hours(30)]).risks.map(\.email) == [b, c])
    }

    @Test func `Every account that comes first counts, except a full one`() throws {
        // c gets its turn only after a and b, although the plan is still on a when c resets.
        let resets: [String: Date?] = [a: hours(20), b: hours(30), c: hours(10)]
        let risk = try #require(outlook(steps(), [50, 20, 5], resets).risks.first)
        #expect(risk.email == c && risk.ahead == [a, b] && risk.leftAhead == 130)
        #expect(outlook(steps(), [50, 100, 5], resets).risks.first?.ahead == [a])
    }

    @Test func `Soonest first keeps the account in use and puts an unknown reset last`() {
        let read = accounts(planUsage(active: a, [50, 20, 5], resets: [a: hours(40), b: nil as Date?, c: hours(30)]))
        #expect(PlanOutlook.soonestFirst(steps(), read, now: start).map(\.email) == [a, c, b])
    }

    @Test func `The suggestion moves an account that was reset too early to the end, unless the user wants it to keep its place`() throws {
        // Both reset before a must be left, so every order can lose both. a, c, b needs the least to be used up first,
        // but only if c, once it has a whole new week, does not come before b.
        let resets: [String: Date?] = [a: hours(40), b: hours(30), c: hours(10)]
        let read = accounts(planUsage(active: a, [50, 20, 5], resets: resets))
        func suggestion(_ given: [SwitchPlan.Step]) -> PlanOutlook? {
            PlanOutlook.suggestion(insteadOf: outlook(given, [50, 20, 5], resets), read, leavesNow: false, now: start, until: planEnd)
        }
        let best = try #require(suggestion(steps()))
        #expect(best.steps.map(\.email) == [a, c, b])
        #expect(best.steps.map(\.afterReset) == [nil, .end, .end])
        #expect(best.risks.map(\.leftAhead) == [50, 50])
        #expect(suggestion(best.steps) == nil)
        var keeps = steps()
        keeps[2].afterReset = .keep
        #expect(suggestion(keeps) == nil)
    }

    // MARK: - Proposal

    func proposal(_ steps: [SwitchPlan.Step], used: [Double?] = [50, 20, 5], _ resets: [String: Date?]) -> PlanProposal {
        PlanProposal(plan: SwitchPlan(steps: steps, until: planEnd, interval: 60),
                     accounts: accounts(planUsage(active: a, used, resets: resets)), now: start)
    }

    @Test func `The proposal shows what Claude needs to ask and to propose`() {
        let t = { SwitchAt.timestamp(hours($0)) }
        let text = proposal(steps(), [a: hours(20), b: hours(30), c: hours(10)]).text
        #expect(text.hasPrefix("""
        plan until \(SwitchAt.timestamp(planEnd)), checking every 60 s, rules: use what expires first
          1. a@example.com: 50% now, 7-day reset \(t(20)), leaves at 99%, or 100% (limit really reached) in the last hour before its 7-day reset, at the latest at that reset
          2. b@example.com: 20% now, 7-day reset \(t(30)), leaves at 99%, or 100% (limit really reached) in the last hour before its 7-day reset, at the latest at that reset
          3. c@example.com: 5% now, 7-day reset \(t(10)), leaves at 99%, or 100% (limit really reached) in the last hour before its 7-day reset, at the latest at that reset
          100% means that a request was stopped by the limit, not the percentage that is shown
          the account that is taken last stays in use after the plan
        ask the user what to do after a reset before the account's turn, keep its place or move to the end (--after-reset keep | end):
          c@example.com resets \(t(10)) and may reset before its turn
        quota that this order can lose:
          c@example.com: up to 95% is lost at its reset \(t(10)), unless a@example.com and b@example.com (130% left) are left before it
        another order can save more quota, soonest reset first: a@example.com, c@example.com (to the end if it resets before its turn), b@example.com
          c@example.com: up to 95% is lost at its reset \(t(10)), unless a@example.com (50% left) is left before it
        what happens in each case:
          R1 
        """))
        #expect(text.contains("  R8 an account resets before its turn: b@example.com, c@example.com: not chosen yet, keep the place, and Claude asks if another order can then save more quota\n"))
        #expect(text.hasSuffix("\n  quota that is spent does not come back"))
    }

    @Test func `A better order is named, and the user's own order stays`() {
        let shown = proposal(steps(), [a: hours(10), b: hours(30), c: hours(20)])
        #expect(shown.better?.steps.map(\.email) == [a, c, b])
        #expect(shown.text.contains("\nanother order can save more quota, soonest reset first: a@example.com, c@example.com, b@example.com\n  nothing is known to be lost\n"))
        #expect(shown.text.contains("\n  2. b@example.com: "))
        #expect(proposal(steps(), [a: hours(10), b: hours(20), c: hours(30)]).better == nil)
    }

    @Test func `An answered question is not asked again`() {
        var chosen = steps()
        chosen[2].afterReset = .end
        let shown = proposal(chosen, [a: hours(20), b: hours(30), c: hours(10)])
        #expect(shown.questions.isEmpty)
        #expect(!shown.text.contains("ask the user"))
        #expect(shown.text.contains("; if it resets before its turn, it moves to the end\n"))
        #expect(shown.text.contains("c@example.com: move to the end; b@example.com: keep the place, and Claude asks"))
    }

    @Test func `A full account is said to reset before its turn`() {
        #expect(proposal(steps(), used: [50, 100, 5], [a: hours(3), b: hours(10), c: hours(30)]).text
            .contains("  b@example.com resets \(SwitchAt.timestamp(hours(10))) and will reset before its turn, because it is full now\n"))
    }

    @Test(arguments: PlanRules.allCases)
    func `Every route of the issue is shown once, for this plan`(rules: PlanRules) {
        var mixed = steps(rules)
        mixed[1] = .init(email: b, leave: .usage(95))
        let routes = proposal(mixed, [:]).routes
        #expect(routes.map(\.id) == (1...10).map { "R\($0)" })
        #expect(routes[1].result == "a@example.com, c@example.com: switch to the next free account; b@example.com: stay, because a condition was given")
    }

    @Test func `Use everything up is written out`() {
        let text = proposal(steps(.everything), [a: hours(20)]).text
        #expect(text.contains("rules: use everything up\n"))
        #expect(text.contains("leaves at 100% (limit really reached), at the latest at its 7-day reset\n"))
    }
}
