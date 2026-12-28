import Foundation
import Testing
@testable import CswapCore

struct SwitchDecisionTests {
    let until = start + 6 * 3600

    func decide(_ json: String, at: Double = 99, errors: LimitErrors? = nil, now: Date = start) -> SwitchDecision {
        SwitchDecision.decide(accounts: accounts(json), from: AccountID(from), to: AccountID(to), at: LeaveRule(percent: at, exact: true), errors: errors, until: until, now: now)
    }

    func decide(_ a: Row, _ b: Row = Row(email: to, seven: 5)) -> SwitchDecision {
        decide(listJSON(active: from, [a, b]))
    }

    @Test(arguments: [(98.9, SwitchDecision.wait), (99, .switchNow), (100, .switchNow)])
    func `Threshold is inclusive`(pct: Double, expected: SwitchDecision) {
        #expect(decide(usage(pct)) == expected)
    }

    /// 100% means that the limit was reached, not the percentage that is shown.
    @Test func `At 100 percent the limit decides, not the percentage`() {
        let error = LimitErrors(weekly: [until])
        for shown in [99.0, 100] {
            #expect(decide(usage(shown), at: 100) == .waitForLimit)
            #expect(decide(usage(shown), at: 100, errors: LimitErrors(weekly: [until + 3600])) == .waitForLimit)
            #expect(decide(usage(shown), at: 100, errors: error) == .switchNow)
        }
        #expect(decide(usage(98.9), at: 100, errors: error) == .wait)
        #expect(decide(usage(100, active: third), at: 100, errors: error) == .stop(.activeChanged(AccountID(third))))
        #expect(decide(usage(100), at: 100, errors: error, now: until) == .stop(.untilPassed))
    }

    @Test(arguments: [99.5, 99.9, 100])
    func `A target at 99 percent is full, whatever the threshold`(at: Double) {
        let error = LimitErrors(weekly: [until])
        #expect(decide(usage(100, 99), at: at, errors: error) == .stop(.targetUnavailable(.known(99))))
        #expect(decide(usage(100, 98.9), at: at, errors: error) == .switchNow)
    }

    @Test func `The higher window counts`() {
        #expect(decide(Row(email: from, five: 99, seven: 10)) == .switchNow)
        #expect(decide(Row(email: from, five: 10, seven: 99)) == .switchNow)
        #expect(decide(Row(email: from, five: 98, seven: 98)) == .wait)
    }

    @Test func `Per-model windows do not count`() {
        #expect(decide(Row(email: from, seven: 50, scoped: 100)) == .wait)
        #expect(decide(Row(email: from, seven: 99), Row(email: to, seven: 5, scoped: 100)) == .switchNow)
    }

    @Test func `A stale reading above the threshold waits`() {
        #expect(decide(Row(email: from, seven: 100, status: "unavailable")) == .wait)
    }

    @Test func `A reading from before the window's reset waits`() {
        #expect(decide(Row(email: from, five: 100, seven: 50, fiveResets: "2026-12-28T07:59:00+08:00")) == .wait)
    }

    @Test func `A reading without usage windows waits`() {
        #expect(decide(Row(email: from)) == .wait)
    }

    @Test(arguments: [99.0, 100])
    func `A full target stops`(pct: Double) {
        #expect(decide(usage(99, pct)) == .stop(.targetUnavailable(.known(pct))))
    }

    @Test(arguments: ["unavailable", "relogin_required"])
    func `A target with unknown usage is waited for`(status: String) {
        #expect(decide(Row(email: from, seven: 99), Row(email: to, seven: 100, status: status)) == .waitForTarget)
        #expect(decide(Row(email: from, seven: 98), Row(email: to, seven: 100, status: status)) == .wait)
    }

    @Test func `A target that is no longer in the list stops`() {
        #expect(decide(listJSON(active: from, [Row(email: from, seven: 99)]))
            == .stop(.targetUnavailable(.unknown("not in cswap list"))))
    }

    @Test func `A target that has just reset is read again`() {
        #expect(decide(Row(email: from, seven: 99), Row(email: to, five: 100, seven: 5, fiveResets: "2026-12-28T07:59:00+08:00")) == .waitForTarget)
    }

    @Test func `A full target does not matter before the threshold`() {
        #expect(decide(usage(98, 100)) == .wait)
    }

    @Test(arguments: [to, third])
    func `Another active account stops`(active: String) {
        #expect(decide(usage(100, active: active)) == .stop(.activeChanged(AccountID(active))))
    }

    @Test func `No active account waits`() {
        #expect(decide(usage(100, active: nil)) == .wait)
    }

    @Test func `The end time stops, even at the threshold`() {
        #expect(decide(usage(100), now: until) == .stop(.untilPassed))
        #expect(decide(usage(100), now: until - 1) == .switchNow)
    }
}
