import Foundation
import Testing
@testable import CswapCore

/// Issue 19: 100% means that the limit was reached, not the percentage that is shown.
struct PlanLimitTests {
    let h = PlanHarness()
    static let sets = PlanRules.allCases

    /// All three accounts follow the rule set. a is in its last hour from the start, so both sets leave it at 100%.
    func plan(_ rules: PlanRules = .everything, until: Date = planEnd) -> SwitchPlan {
        SwitchPlan(steps: [a, b, c].map { .init(email: $0, leave: rules.leave) }, until: until, interval: 60)
    }

    func minutes(_ value: Double) -> Date { start + value * 60 }
    let reset = start + 58 * 60

    init() { h.resets[a] = reset; h.used[0] = 100 }

    /// Someone switches by hand, which ends the plan.
    func endAt(_ minutes: Double) { if h.clock >= self.minutes(minutes) { h.active = h.active == a ? c : a } }

    @Test(arguments: sets)
    func `100 percent shown without an error is not left before the reset`(rules: PlanRules) {
        h.beforeRead = { [h] in
            if h.clock >= reset { h.used[0] = 0; h.resets[a] = reset + 7 * 86400 }
            if h.at(2) { h.active = a }
        }
        let progress = h.resume(plan(rules))
        #expect(progress.switches.map(\.startedAt) == [reset])
        #expect(h.lines.contains { $0.hasSuffix("; a@example.com shows 100%, but no request stopped by its limit was found yet") })
    }

    @Test(arguments: sets, [99.0, 100])
    func `With the error the account is left once`(rules: PlanRules, shown: Double) {
        h.used[0] = shown
        h.beforeRead = { [h] in
            if h.clock >= minutes(10) { h.stop(a) }
            endAt(30)
        }
        let progress = h.resume(plan(rules))
        #expect(h.switches == [b])
        #expect(progress.switches.map(\.startedAt) == [minutes(10)])
    }

    @Test func `The 5-hour limit counts too`() {
        h.used[0] = 50
        h.five[a] = (100, start + 3 * 3600)
        h.beforeRead = { [h] in
            if h.clock >= minutes(10) { h.log(FakeLogs.limitText("session", resets: start + 3 * 3600, form: "h:mma")) }
            endAt(30)
        }
        #expect(h.resume(plan()).switches.map(\.startedAt) == [minutes(10)])
    }

    @Test(arguments: sets)
    func `With the error but below 99 percent it stays, and leaves once 99 is reported`(rules: PlanRules) {
        h.used[0] = 98
        h.beforeRead = { [h] in
            if h.clock >= minutes(5) { h.stop(a) }
            if h.clock >= minutes(20) { h.used[0] = 99 }
            endAt(30)
        }
        #expect(h.resume(plan(rules)).switches.map(\.startedAt) == [minutes(20)])
    }

    @Test func `At 99 percent before the last hour nothing changes`() {
        h.resets[a] = start + 5 * 3600
        h.used[0] = 99
        h.beforeRead = { endAt(5) }
        #expect(h.resume(plan(.expiringFirst)).switches.map(\.startedAt) == [start])
    }

    @Test(arguments: [LeaveCondition.usage(99), .time(start + 600)])
    func `A condition of the user's own needs no error`(leave: LeaveCondition) {
        let plan = SwitchPlan(steps: [.init(email: a, leave: leave), .init(email: b, leave: .useUp), .init(email: c, leave: .useUp)], until: planEnd, interval: 60)
        h.beforeRead = { endAt(20) }
        #expect(h.resume(plan).switches.map(\.startedAt) == [leave.time ?? start])
    }

    /// a and b reset together. Sessions keep the login of a for a while after the switch.
    @Test func `A late error of the account just left does not count for the next one`() {
        h.resets = [a: start + 86400, b: start + 86400]
        h.beforeRead = { [h] in
            if h.clock >= minutes(10), h.active == a { h.stop(a) }
            if h.clock >= minutes(11) { h.log(FakeLogs.limitText(resets: start + 86400), at: minutes(10) + 25, once: "late") }
            if h.clock >= minutes(30), h.active == b { h.used[1] = 100 }
            if h.clock >= minutes(50) { h.log(FakeLogs.limitText(resets: start + 86400), once: "own") }
        }
        let progress = h.resume(plan())
        #expect(h.switches == [b, c])
        #expect(progress.switches.map(\.startedAt) == [minutes(10), minutes(50)])
    }

    @Test func `Errors that are not this account's own are passed over`() {
        h.beforeRead = { [h] in
            h.log(FakeLogs.limitText(resets: reset), at: start - 60, once: "before")
            h.log(FakeLogs.limitText("Fable", resets: reset), once: "model")
            h.log(FakeLogs.limitText(resets: reset + 3600), once: "another account")
            h.log("You've hit your weekly limit, try later", once: "unknown form")
            h.logs.write([FakeLogs.user(at: h.clock, FakeLogs.limitText(resets: reset))], at: h.clock)
            endAt(30)
        }
        #expect(h.resume(plan()).switches.isEmpty)
    }

    /// The first look at the logs can take seconds.
    @Test func `A manual switch while the logs are read ends the plan`() {
        h.stop(a)
        h.beforeRead = { [h] in if h.looks > 0 { h.active = c } }
        let progress = h.resume(plan())
        #expect(h.switches.isEmpty)
        #expect(progress.ended?.reason == .switchedByHand(c))
        #expect(h.reads == 2)
    }

    @Test func `When cswap cannot be read after the look, the error is kept`() {
        h.stop(a)
        h.beforeRead = { [h] in
            h.readable = h.reads != 2
            endAt(30)
        }
        #expect(h.resume(plan()).switches.map(\.startedAt) == [minutes(1)])
        #expect(h.looks == 1)
    }

    @Test func `An error while every account is full is kept until one is free`() {
        h.resets[a] = start + 86400
        h.used = [99, 100, 100]
        h.beforeRead = { [h] in
            if h.clock >= minutes(10) { h.stop(a) }
            if h.at(5) { h.used[2] = 0 }
            if h.at(6) { h.active = a }
        }
        let progress = h.resume(plan())
        #expect(progress.switches.map(\.to) == [c])
        #expect(progress.switches.map(\.startedAt) == [start + 5 * 3600])
    }

    @Test func `A restart after the error does not lose it`() {
        // The error was logged while the watcher did not run.
        let plan = plan()
        h.store.save(PlanProgress(plan: plan, startedAt: start))
        h.stop(a, at: minutes(5))
        h.clock = minutes(20)
        h.beforeRead = { endAt(30) }
        #expect(h.resume(plan).switches.map(\.startedAt) == [minutes(20)])
    }

    @Test func `An error that was seen is stored, as a time only`() throws {
        let plan = plan()
        h.used = [100, 100, 100]
        h.beforeRead = { [h] in
            h.stop(a)
            endAt(5)
        }
        h.resume(plan)
        let stored = try #require(h.store.load())
        #expect(stored.limitErrors == LimitErrors(weekly: [reset]))
        let text = try String(contentsOf: h.store.url, encoding: .utf8)
        for word in ["hit your", "Taipei", "jsonl", h.logs.root.lastPathComponent] { #expect(!text.contains(word)) }
    }

    @Test func `Progress stored by 0.5.0 is read`() throws {
        h.store.save(PlanProgress(plan: plan(), startedAt: start))
        let text = try String(contentsOf: h.store.url, encoding: .utf8)
        #expect(!text.contains("limitErrors") && !text.contains("notStopped"))
        #expect(h.store.load()?.current == a)
    }

    @Test(arguments: sets)
    func `Unreadable logs are said once and do not end the plan`(rules: PlanRules) throws {
        try FileManager.default.removeItem(at: h.logs.root)
        h.beforeRead = { [h] in
            if h.clock >= reset { h.used[0] = 0; h.resets[a] = reset + 7 * 86400 }
            if h.at(2) { h.active = a }
        }
        #expect(h.resume(plan(rules)).switches.map(\.startedAt) == [reset])
        #expect(h.lines.filter { $0.contains("Claude Code's session logs cannot be read, so it stays") }.count == 1)
    }

    @Test func `The end time ends the plan also without an error`() {
        #expect(h.resume(plan(until: minutes(30))).ended == .init(reason: .deadline, at: minutes(30)))
        #expect(h.switches.isEmpty)
    }

    /// The logs can be large, so they are read only when an error could make a difference.
    @Test func `The logs are read only while the account is at its limit without an error`() {
        h.used[0] = 98
        h.beforeRead = { [h] in
            if h.clock <= minutes(10) { #expect(h.looks == 0) }
            if h.clock >= minutes(10) { h.used = [100, 100, 100] }
            if h.clock >= minutes(19) { h.stop(a) }
            endAt(30)
        }
        h.resume(plan())
        // Once a minute from 10 to 19, and not again while no account is free.
        #expect(h.looks == 10)
    }

    // MARK: - What is shown

    @Test func `The status says that the account shows its limit but was not stopped`() {
        var lines: [String] = []
        h.beforeRead = { [h] in
            if h.clock == minutes(2) { lines = h.store.load()?.statusLines ?? [] }
            endAt(5)
        }
        h.resume(plan())
        #expect(lines[1] == "  1. a@example.com: in use, shows 100% but no request stopped by its limit was found yet, leaves at 100% (limit really reached), at the latest at its 7-day reset \(SwitchAt.timestamp(reset))")
    }

    @Test func `The dry run does not count a percentage as the limit`() {
        let outcome = h.subject.preview(steps: plan().steps, until: planEnd, interval: 60)
        #expect(outcome.exit == .wouldWait)
        #expect(outcome.line.hasPrefix("would keep waiting: a@example.com is at 100% and leaves at 100% (limit really reached), "))
        #expect(h.looks == 0)
    }

    @Test func `The proposal says what 100 percent means and what it costs`() {
        func text(_ leave: LeaveCondition) -> String {
            PlanProposal(plan: SwitchPlan(steps: [a, b].map { .init(email: $0, leave: leave) }, until: planEnd, interval: 60),
                         accounts: accounts(planUsage(active: a, [50, 5, 5])), now: start).text
        }
        for leave in [LeaveCondition.standard, .useUp, .usage(100), .time(start + 3600)] {
            #expect(text(leave).contains("\n  100% means that a request was stopped by the limit, not the percentage that is shown\n"))
            #expect(text(leave).contains("; an account that only shows 100% is not left yet\n"))
            #expect(text(leave).contains("\n  at 100% at least one request fails before the switch; the session it stops is told to go on 2 to 7 minutes after it\n"))
        }
        #expect(text(.usage(100)).contains(", leaves at 100% (limit really reached)\n"))
        #expect(!text(.usage(95)).contains("100%"))
    }
}
