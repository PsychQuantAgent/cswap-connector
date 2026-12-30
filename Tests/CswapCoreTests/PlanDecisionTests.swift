import Foundation
import Testing
@testable import CswapCore

/// Every rule of issue 13 that decides something, on the pure function.
struct PlanDecisionTests {
    func decide(_ used: [Double?], active: String? = a, now: Date = start) -> PlanDecision {
        decide(makePlan(), nil, active: active, used, now: now)
    }

    func decide(_ plan: SwitchPlan, _ used: [Double?], now: Date = start) -> PlanDecision {
        decide(plan, nil, used, now: now)
    }

    func decide(_ plan: SwitchPlan, _ progress: PlanProgress?, active: String? = a, _ used: [Double?], now: Date = start) -> PlanDecision {
        PlanDecision.decide(plan: plan, progress: progress ?? fresh(plan), accounts: accounts(planUsage(active: active, used)), now: now)
    }

    func fresh(_ plan: SwitchPlan = makePlan()) -> PlanProgress { PlanProgress(plan: plan, startedAt: start) }

    func attempt(_ from: String, _ to: String, finished: Bool = true) -> PlannedSwitch {
        PlannedSwitch(from: from, to: to, startedAt: start, fromUsed: "99%", toUsed: "5%", skipped: [], finished: finished)
    }

    /// The plan left `a` for `target`.
    func after(_ target: String, plan: SwitchPlan = makePlan()) -> PlanProgress {
        fresh(plan).trying(attempt(a, target)).confirming(target, at: start)
    }

    @Test func `Below the leave condition it stays`() {
        #expect(decide([98.9, 5, 5]) == .wait(.staying))
    }

    @Test func `At the leave condition it takes the next account`() {
        #expect(decide([99, 5, 5]) == .switchTo(b, skipping: []))
    }

    @Test func `A full account is skipped`() {
        #expect(decide([99, 100, 5]) == .switchTo(c, skipping: [SkippedAccount(email: b, reason: "full at 100%")]))
    }

    @Test func `A skipped account is used later once it has reset`() {
        let progress = after(c)
        #expect(decide(makePlan(), progress, active: c, [100, 100, 99]) == .wait(.noneAvailable))
        #expect(decide(makePlan(), progress, active: c, [100, 0, 99]) == .switchTo(b, skipping: []))
    }

    @Test func `A reset does not interrupt the account in use`() {
        #expect(decide(makePlan(), after(c), active: c, [0, 0, 98]) == .wait(.staying))
    }

    @Test func `An account that was left is not used again`() {
        #expect(decide(makePlan(), after(b), active: b, [0, 99, 100]) == .wait(.noneAvailable))
    }

    @Test func `An unreadable account is neither full nor free`() {
        #expect(decide([99, nil, 100]) == .wait(.noneAvailable))
        #expect(decide([99, nil, 5]) == .switchTo(c, skipping: [SkippedAccount(email: b, reason: "usage unknown (unavailable)")]))
    }

    @Test func `Unreadable usage of the account in use never counts as its limit`() {
        #expect(decide([nil, 5, 5]) == .wait(.staying))
    }

    @Test func `Each account has its own limit`() {
        let plan = makePlan([.usage(80), .usage(60), .usage(99)])
        #expect(decide(plan, [79, 5, 5]) == .wait(.staying))
        #expect(decide(plan, [80, 60, 61]) == .switchTo(c, skipping: [SkippedAccount(email: b, reason: "full at 60%")]))
    }

    @Test func `A reading from before a reset is not trusted`() {
        let rows = [Row(email: a, seven: 99, sevenResets: farReset), Row(email: b, seven: 5, sevenResets: "2026-12-28T07:59:00+08:00")]
        let plan = SwitchPlan(steps: [.init(email: a, leave: .usage(99)), .init(email: b, leave: .usage(99))], until: planEnd, interval: 60)
        #expect(PlanDecision.decide(plan: plan, progress: fresh(plan), accounts: accounts(listJSON(active: a, rows)), now: start)
            == .wait(.noneAvailable))
    }

    // MARK: - The last hour before the weekly reset

    /// `a` is in use at `used`, this long before its 7-day reset. nil: cswap gives no reset time.
    /// `stopped`: a request was stopped by its weekly limit.
    func lastHour(_ leave: LeaveCondition, _ used: Double, minutesLeft: Double?, stopped: Bool = false, b other: Double = 5) -> PlanDecision {
        let plan = makePlan([leave, .standard, .standard])
        let errors = LimitErrors(weekly: stopped ? [start + (minutesLeft ?? 0) * 60] : [])
        let json = planUsage(active: a, [used, other, 5], firstResets: minutesLeft.map { SwitchAt.timestamp(start + $0 * 60) })
        return PlanDecision.decide(plan: plan, progress: fresh(plan).finding(errors, now: start), accounts: accounts(json), now: start)
    }

    @Test(arguments: [LeaveCondition.standard, .time(start + 7200)])
    func `Without a percentage an account is left in its last hour once its limit was reached`(leave: LeaveCondition) {
        #expect(lastHour(leave, 98.9, minutesLeft: 61) == .wait(.staying))
        #expect(lastHour(leave, 99, minutesLeft: 61) == .switchTo(b, skipping: []))
        #expect(lastHour(leave, 98.9, minutesLeft: 60, stopped: true) == .wait(.staying))
        for used in [99.0, 100] {
            #expect(lastHour(leave, used, minutesLeft: 60) == .wait(.limitNotReached))
            #expect(lastHour(leave, used, minutesLeft: 59) == .wait(.limitNotReached))
            #expect(lastHour(leave, used, minutesLeft: 59, stopped: true) == .switchTo(b, skipping: []))
        }
    }

    @Test func `Without a known weekly reset the limit is 99 percent`() {
        #expect(lastHour(.standard, 99, minutesLeft: nil) == .switchTo(b, skipping: []))
    }

    @Test func `An explicit percentage also holds in the last hour`() {
        #expect(lastHour(.usage(99), 99, minutesLeft: 59) == .switchTo(b, skipping: []))
        #expect(lastHour(.usage(80), 80, minutesLeft: 59) == .switchTo(b, skipping: []))
    }

    @Test func `An account in its last hour is not taken from 99 percent on`() {
        let plan = SwitchPlan(steps: [b, a, c].map { .init(email: $0, leave: .standard) }, until: planEnd, interval: 60)
        let json = planUsage(active: b, [99, 99, 5], firstResets: SwitchAt.timestamp(start + 59 * 60))
        #expect(PlanDecision.decide(plan: plan, progress: fresh(plan), accounts: accounts(json), now: start)
            == .switchTo(c, skipping: [SkippedAccount(email: a, reason: "full at 99%")]))
    }

    // MARK: - Time-based conditions

    @Test func `An account with a leave time is left at that time`() {
        let plan = makePlan([.time(start + 3600), .usage(99), .usage(99)])
        #expect(decide(plan, [98.9, 5, 5], now: start + 3599) == .wait(.staying))
        #expect(decide(plan, [nil, 5, 5], now: start + 3599) == .wait(.staying))
        #expect(decide(plan, [10, 5, 5], now: start + 3600) == .switchTo(b, skipping: []))
        #expect(decide(plan, [nil, 5, 5], now: start + 3600) == .switchTo(b, skipping: []))
    }

    @Test func `An account with a leave time is left earlier when it is full`() {
        let plan = makePlan([.time(start + 3600), .usage(99), .usage(99)])
        #expect(decide(plan, [99, 5, 5]) == .switchTo(b, skipping: []))
        #expect(decide(plan, [99, 100, 100]) == .wait(.noneAvailable))
    }

    @Test func `An account whose leave time has passed is not taken`() {
        let plan = makePlan([.usage(99), .time(start + 3600), .usage(99)])
        #expect(decide(plan, [99, 5, 5]) == .switchTo(b, skipping: []))
        guard case .switchTo(c, let skipped) = decide(plan, [99, 5, 5], now: start + 3600) else { Issue.record("expected c"); return }
        #expect(skipped.first?.reason.hasPrefix("its leave time ") == true)
    }

    @Test func `An account with a time condition is full at 99 percent`() {
        let plan = makePlan([.usage(99), .time(start + 3600), .usage(99)])
        #expect(decide(plan, [99, 99, 5]) == .switchTo(c, skipping: [SkippedAccount(email: b, reason: "full at 99%")]))
    }

    // MARK: - Ending

    @Test func `It ends on the last unused account`() {
        let progress = after(b).trying(attempt(b, c)).confirming(c, at: start)
        #expect(decide(makePlan(), progress, active: c, [99, 99, 5]) == .stop(.lastAccount))
        // Also when nothing can be read: a crash after the last switch must not keep the plan alive.
        #expect(PlanDecision.decide(plan: makePlan(), progress: progress, accounts: nil, now: start) == .stop(.lastAccount))
    }

    @Test func `It ends at the deadline`() {
        #expect(decide([99, 5, 5], now: planEnd) == .stop(.deadline))
        #expect(decide([99, 5, 5], now: planEnd - 1) == .switchTo(b, skipping: []))
        #expect(PlanDecision.decide(plan: makePlan(), progress: fresh(), accounts: nil, now: planEnd) == .stop(.deadline))
    }

    @Test func `It ends when someone switched by hand`() {
        #expect(decide([99, 5, 5], active: c) == .stop(.switchedByHand(c)))
        #expect(decide([99, 5, 5], active: "d@example.com") == .wait(.noActiveAccount))
        // Back to an account the plan has left.
        #expect(decide(makePlan(), after(b), active: a, [0, 5, 5]) == .stop(.switchedByHand(a)))
    }

    @Test func `No active account and a failed read are not a manual switch`() {
        #expect(decide([99, 5, 5], active: nil) == .wait(.noActiveAccount))
        #expect(PlanDecision.decide(plan: makePlan(), progress: fresh(), accounts: nil, now: start) == .wait(.noReading))
    }

    // MARK: - Attempts

    @Test func `A failed switch is decided again`() {
        let progress = fresh().trying(attempt(a, b))
        #expect(decide(makePlan(), progress, [99, 5, 5], now: start + 59) == .wait(.retryingLater))
        #expect(decide(makePlan(), progress, [99, 5, 5], now: start + 60) == .switchTo(b, skipping: []))
        #expect(decide(makePlan(), progress, [99, 100, 5], now: start + 59) == .wait(.retryingLater))
        #expect(decide(makePlan(), progress, [99, 100, 5], now: start + 60) == .switchTo(c, skipping: [SkippedAccount(email: b, reason: "full at 100%")]))
    }

    @Test func `Its own switch is not a manual one`() {
        let progress = fresh().trying(attempt(a, b, finished: false))
        #expect(decide(makePlan(), progress, active: b, [99, 5, 5]) == .confirmed(b))
        #expect(decide(makePlan(), progress, active: b, [99, 5, 5], now: planEnd) == .confirmed(b))
        #expect(decide(makePlan(), progress, active: c, [99, 5, 5]) == .stop(.switchedByHand(c)))
        // An earlier attempt can still take effect after a later one to another account.
        #expect(decide(makePlan(), progress.trying(attempt(a, c)), active: b, [99, 5, 5]) == .confirmed(b))
    }

    @Test func `Only an attempt that can still have worked explains its account being active`() {
        let started = fresh().trying(attempt(a, b, finished: false))
        let still = accounts(planUsage(active: a, [99, 5, 5]))
        let settled = started.failing("exit code 1", exited: true, active: a, at: start)
        #expect(decide(makePlan(), settled, active: b, [99, 5, 5]) == .stop(.switchedByHand(b)))
        #expect(decide(makePlan(), started.failing("", exited: true, active: nil, at: start).noting(still, now: start), active: b, [99, 5, 5]) == .stop(.switchedByHand(b)))

        let open = [
            started.failing("", exited: true, active: nil, at: start),
            started.failing("", exited: false, active: a, at: start).noting(still, now: start),
            started.noting(still, now: start),
            // A second try that ended does not settle a first one that may still run.
            started.trying(attempt(a, b, finished: false)).failing("", exited: true, active: a, at: start),
            settled.trying(attempt(a, b, finished: false)),
        ]
        for progress in open { #expect(decide(makePlan(), progress, active: b, [99, 5, 5]) == .confirmed(b)) }
    }

    @Test func `An interrupted switch gets time to finish before the next one`() {
        let progress = fresh().trying(attempt(a, b, finished: false))
        #expect(decide(makePlan(), progress, [99, 5, 5], now: start + 119) == .wait(.interruptedSwitch(b)))
        #expect(decide(makePlan(), progress, [99, 5, 5], now: start + 120) == .switchTo(b, skipping: []))
    }
}
