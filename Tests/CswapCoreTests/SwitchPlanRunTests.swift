import Foundation
import Testing
@testable import CswapCore

struct SwitchPlanRunTests {
    let h = PlanHarness()

    @Test func `Uses every account in order and ends on the last one`() throws {
        h.beforeRead = { [h] in
            if h.at(1), h.active == a { h.used[0] = 99 }
            if h.at(5), h.active == b { h.used[1] = 99 }
        }
        let progress = h.resume()
        #expect(h.switches == [b, c])
        #expect(progress.ended?.reason == .lastAccount)
        #expect(progress.switches.map(\.startedAt) == [start + 3600, start + 5 * 3600])
        #expect(progress.switches.map(\.fromUsed) == ["99%", "99%"])
        #expect(progress.switches.map(\.toUsed) == ["5%", "5%"])
        #expect(h.lines.contains("switched: b@example.com is now active (a@example.com 99%, b@example.com 5%)"))
        #expect(h.store.load() == progress)
    }

    @Test func `A full account is skipped, resets, and is used later`() {
        h.used = [99, 100, 5]
        h.beforeRead = { [h] in
            if h.at(2) { h.used[1] = 0 }
            if h.at(3) { h.used[2] = 99 }
        }
        let progress = h.resume()
        #expect(h.switches == [c, b])
        #expect(progress.switches.map(\.skipped) == [[SkippedAccount(email: b, reason: "full at 100%")], []])
        #expect(progress.switches.last?.startedAt == start + 3 * 3600)
        #expect(progress.ended?.reason == .lastAccount)
    }

    @Test func `All full, then one resets`() {
        h.used = [99, 100, 100]
        h.beforeRead = { [h] in
            if h.at(4) { h.used[2] = 0 }
            if h.at(5) { h.active = a }
        }
        let progress = h.resume()
        #expect(h.switches == [c])
        #expect(progress.switches.first?.startedAt == start + 4 * 3600)
        #expect(h.lines.filter { $0.contains("no unused account can be taken") }.count == 1)
    }

    @Test func `Unreadable usage is waited out`() {
        h.used = [99, nil, nil]
        h.beforeRead = { [h] in
            h.readable = !h.at(0.5) || h.at(1)
            if h.at(1) { h.used = [99, 5, 99] }
            if h.at(2) { h.active = "x" }
        }
        #expect(h.resume().switches.map(\.to) == [b])
        #expect(h.switches == [b])
    }

    @Test func `A failed switch is tried again after a wait`() {
        h.used[0] = 99
        h.behaviour = [.fails, .fails]
        h.beforeRead = { [h] in if h.at(1) { h.active = c } }
        let progress = h.resume()
        #expect(h.switches == [b, b, b])
        #expect(progress.switches.first?.startedAt == start + 180)
        #expect(progress.switches.first?.attempts == 3)
        #expect(h.lines.filter { $0.hasPrefix("switch attempt failed: a@example.com is still active (cswap: Keychain locked)") }.count == 1)
        #expect(progress.ended?.reason == .switchedByHand(c))
    }

    @Test func `Failed switches are tried again after 1, 2, 5 and then every 10 minutes`() {
        h.used[0] = 99
        h.behaviour = Array(repeating: .fails, count: 20)
        h.beforeRead = { [h] in if h.at(0.6) { h.active = c } }
        h.resume()
        #expect(h.switchTimes == [0, 1, 3, 8, 18, 28].map { start + $0 * 60 })
    }

    @Test func `The waits start over after a switch that worked`() {
        h.used = [99, 99, 5]
        h.beforeRead = { [h] in h.used[1] = h.active == b ? 99 : 5 }
        h.behaviour = [.fails, .fails, .works, .fails, .works]
        h.resume()
        #expect(h.switches == [b, b, b, c, c])
        #expect(h.switchTimes == [0, 1, 3, 4, 5].map { start + $0 * 60 })
    }

    @Test func `A wait after a failure also holds for another account and across a restart`() {
        h.store.save(PlanProgress(plan: makePlan(), startedAt: start).trying(attempt(a, b, finished: false)).failing("busy", exited: true, active: a, at: start))
        h.used = [99, 100, 5]
        h.clock = start + 10
        #expect(h.store.load()?.statusLines.last == "  the last switch attempt failed; the next one is not before \(SwitchAt.timestamp(start + 60))")
        h.resume()
        #expect(h.switches == [c])
        #expect(h.switchTimes == [start + 70])
    }

    @Test func `A switch that worked but reported a timeout is not repeated`() {
        h.used[0] = 99
        h.behaviour = [.worksButTimesOut]
        h.beforeRead = { [h] in if h.at(1) { h.active = a } }
        #expect(h.resume().switches.map(\.to) == [b])
        #expect(h.switches == [b])
    }

    @Test func `A manual switch ends the plan and is not undone`() {
        h.beforeRead = { [h] in if h.at(1) { h.active = c; h.used[0] = 99 } }
        let progress = h.resume()
        #expect(progress.ended == PlanProgress.Ended(reason: .switchedByHand(c), at: start + 3600))
        #expect(h.switches.isEmpty)
        #expect(progress.endLine == "plan ended: c@example.com is active instead of a@example.com, so someone switched by hand")
    }

    @Test func `A manual switch to an account that a failed attempt did not reach ends the plan`() {
        h.used[0] = 99
        h.behaviour = [.fails]
        h.beforeRead = { [h] in
            // Full from then on, so that the plan does not try again.
            if h.at(0.01) { h.used = [99, 100, 100] }
            if h.at(1) { h.active = b }
        }
        let progress = h.resume()
        #expect(h.switches == [b])
        #expect(progress.switches.isEmpty)
        #expect(progress.ended == PlanProgress.Ended(reason: .switchedByHand(b), at: start + 3600))
    }

    @Test func `A failed attempt without a reading since can still have worked`() {
        h.used[0] = 99
        h.behaviour = [.fails]
        h.beforeRead = { [h] in
            h.readable = h.switches.isEmpty || h.at(0.5)
            if h.at(0.5) { h.active = b }
            if h.at(1) { h.active = c }
        }
        #expect(h.resume().switches.map(\.to) == [b])
    }

    @Test func `The first reading after a failed attempt settles it`() {
        h.used[0] = 99
        h.behaviour = [.fails]
        h.beforeRead = { [h] in
            h.readable = h.switches.isEmpty || h.at(0.5)
            if !h.switches.isEmpty { h.used = [99, 100, 100] }
            if h.at(1) { h.active = b }
        }
        #expect(h.resume().ended?.reason == .switchedByHand(b))
    }

    @Test func `A switch that timed out can still take effect later`() {
        h.used[0] = 99
        h.behaviour = [.timesOut]
        h.beforeRead = { [h] in
            if h.at(0.01) { h.used = [99, 100, 100] }
            if h.at(1) { h.active = b }
            if h.at(2) { h.active = c }
        }
        let progress = h.resume()
        #expect(progress.switches.map(\.to) == [b])
        #expect(progress.ended?.reason == .switchedByHand(c))
    }

    @Test func `The deadline ends the plan`() {
        let progress = h.resume()
        #expect(progress.ended == PlanProgress.Ended(reason: .deadline, at: planEnd))
        #expect(h.switches.isEmpty)
        #expect(progress.endLine == "plan ended: the deadline \(SwitchAt.timestamp(planEnd)) passed")
    }

    @Test func `A leave time is met on time, between two checks`() {
        let plan = makePlan([.time(start + 90), .usage(99), .usage(99)])
        h.beforeRead = { [h] in if h.at(1) { h.active = a } }
        #expect(h.resume(plan).switches.map(\.startedAt) == [start + 90])
    }

    @Test func `Each read uses the limit of its own time, also with a long interval`() {
        let plan = SwitchPlan(steps: makePlan([.time(start + 40 * 3600), .standard, .standard]).steps, until: planEnd, interval: 3600)
        // Reads at 2 h, 1 h and 0 h before the reset, and then every hour.
        h.firstResets = SwitchAt.timestamp(start + 2 * 3600)
        h.used[0] = 98
        h.beforeRead = { [h] in
            if h.at(1) { h.used[0] = 99 }
            if h.at(2) { h.used[0] = 0; h.firstResets = SwitchAt.timestamp(start + 2 * 3600 + 7 * 86400) }
            if h.at(5) { h.used[0] = 99 }
            if h.at(6) { h.active = a }
        }
        let progress = h.resume(plan)
        #expect(progress.switches.map(\.startedAt) == [start + 5 * 3600])
        #expect(h.reads == 8)
    }

    @Test func `What is left in the last hour is used up before leaving`() {
        h.firstResets = SwitchAt.timestamp(start + 3600)
        h.used[0] = 99
        h.beforeRead = { [h] in
            if h.at(0.5) { h.used[0] = 100; h.stop(a) }
            if h.at(0.8) { h.active = a }
        }
        #expect(h.resume(makePlan([.standard, .standard, .standard])).switches.map(\.startedAt) == [start + 1800])
    }

    // MARK: - Restarts and crashes

    @Test func `A restart continues with the account in use`() {
        h.store.save(PlanProgress(plan: makePlan(), startedAt: start).trying(attempt(a, b)).confirming(b, at: start))
        h.active = b
        h.used = [0, 99, 5]
        let progress = h.resume()
        #expect(h.switches == [c])
        #expect(progress.switches.map(\.to) == [b, c])
        #expect(progress.ended?.reason == .lastAccount)
    }

    @Test func `The switch is stored before it is made`() {
        h.used[0] = 99
        var stored: PlanProgress?
        h.behaviour = [.works]
        h.beforeRead = { [h] in
            // The read right after the first switch.
            if h.switches.count == 1, stored == nil { stored = h.store.load() }
            if h.at(1) { h.active = a }
        }
        h.resume()
        #expect(stored?.current == a)
        #expect(stored?.attempts.map(\.to) == [b])
        #expect(stored?.attempts.first?.finished == false)
    }

    @Test func `A crash after the switch and before saving it neither repeats it nor calls it manual`() {
        h.store.save(PlanProgress(plan: makePlan(), startedAt: start).trying(attempt(a, b, finished: false)))
        h.active = b
        h.used = [99, 5, 5]
        h.clock = start + 10
        h.beforeRead = { [h] in if h.at(1) { h.used[1] = 99 } }
        let progress = h.resume()
        #expect(h.switches == [c])
        #expect(progress.switches.map(\.to) == [b, c])
        #expect(progress.switches.first?.startedAt == start)
        #expect(progress.ended?.reason == .lastAccount)
    }

    @Test func `A crash during the switch waits for it instead of starting a second one`() {
        h.store.save(PlanProgress(plan: makePlan(), startedAt: start).trying(attempt(a, b, finished: false)))
        h.used = [99, 5, 100]
        h.clock = start + 10
        h.beforeRead = { [h] in
            if h.clock >= start + 60, h.active == a { h.active = b }
            if h.at(1) { h.active = c }
        }
        let progress = h.resume()
        #expect(h.switches.isEmpty)
        #expect(progress.switches.map(\.to) == [b])
    }

    @Test func `A plan that ended before a crash does not go on`() {
        var ended = PlanProgress(plan: makePlan(), startedAt: start)
        ended = ended.ending(.switchedByHand(c), at: start + 60)
        h.store.save(ended)
        h.used[0] = 99
        #expect(h.resume() == ended)
        #expect(h.reads == 0)
        #expect(h.switches.isEmpty)
    }

    @Test func `Progress of another plan is not used`() {
        h.store.save(PlanProgress(plan: makePlan([.usage(50), .usage(50), .usage(50)]), startedAt: start).trying(attempt(a, b)).confirming(b, at: start))
        h.beforeRead = { [h] in if h.at(1) { h.active = c } }
        #expect(h.resume().switches.isEmpty)
        #expect(h.lines.contains("no stored progress for this plan; starting with its first account"))
    }

    @Test func `Without a place to store the attempt it does not switch`() throws {
        try FileManager.default.removeItem(at: h.store.root)
        try Data().write(to: h.store.root)
        h.used[0] = 99
        h.resume()
        #expect(h.switches.isEmpty)
        #expect(h.lines.filter { $0.hasPrefix("could not store the progress") }.count == 1)
    }

    func attempt(_ from: String, _ to: String, finished: Bool = true) -> PlannedSwitch {
        PlannedSwitch(from: from, to: to, startedAt: start, fromUsed: "99%", toUsed: "5%", skipped: [], finished: finished)
    }

    // MARK: - Before registering

    func preview(until: Date? = planEnd, leaves: [LeaveCondition] = [.usage(99), .usage(99), .usage(99)]) -> SwitchAtOutcome {
        h.subject.preview(steps: makePlan(leaves).steps, until: until, interval: 60)
    }

    @Test func `The dry run shows the plan and what would happen now`() {
        h.used = [99, 100, 5]
        let outcome = preview(leaves: [.usage(99), .standard, .time(start + 7200)])
        let far = SwitchAt.timestamp(AccountsBlock.parseDate(farReset)!)
        #expect(outcome.exit == .switched)
        #expect(outcome.line == "would switch: to c@example.com now, skipping b@example.com (full at 100%)")
        #expect(h.lines.count == 1)
        #expect(h.lines[0].hasPrefix("""
        plan until \(SwitchAt.timestamp(planEnd)), checking every 60 s, rules: use what expires first
          1. a@example.com: 99% now, 7-day reset \(far), leaves at 99%
          2. b@example.com: 100% now, 7-day reset \(far), leaves at 99%, or 100% (limit really reached) in the last hour before its 7-day reset, at the latest at that reset
          3. c@example.com: 5% now, 7-day reset \(far), leaves at \(SwitchAt.timestamp(start + 7200)), or earlier at 99%, or 100% (limit really reached) in the last hour before its 7-day reset
          100% means that a request was stopped by the limit, not the percentage that is shown
          the account that is taken last stays in use after the plan

        """))
        #expect(h.switches.isEmpty)
    }

    @Test func `The dry run says why it would wait`() {
        #expect(preview() == SwitchAtOutcome(exit: .wouldWait, line: "would keep waiting: a@example.com is at 50% and leaves at 99%"))
        h.used = [99, 100, nil]
        #expect(preview() == SwitchAtOutcome(
            exit: .wouldWait,
            line: "would keep waiting: a@example.com is at 99%, but no unused account can be taken: b@example.com full at 100%, c@example.com usage unknown (unavailable)"))
    }

    @Test func `The default deadline is the latest weekly reset in the plan`() {
        _ = preview(until: nil)
        #expect(h.lines.first?.hasPrefix("plan until \(SwitchAt.timestamp(AccountsBlock.parseDate(farReset)!)),") == true)
    }

    @Test func `Refused when the first account is not the active one`() {
        h.active = b
        #expect(preview() == SwitchAtOutcome(exit: .activeChanged, line: "not started: the active account is b@example.com, not a@example.com, the first account of the plan"))
        h.active = nil
        #expect(preview().line == "not started: cswap reports no active account")
        #expect(h.lines.isEmpty)
    }

    @Test func `Refused when an account is not listed`() {
        let plan = SwitchPlan(steps: [.init(email: a, leave: .usage(99)), .init(email: "d@example.com", leave: .usage(99))], until: planEnd, interval: 60)
        guard case .failure(let outcome) = h.subject.check(plan) else { Issue.record("expected a failure"); return }
        #expect(outcome == SwitchAtOutcome(exit: .badArguments, line: "--account d@example.com is not in `cswap list`"))
    }

    @Test func `Refused when a leave time is after the default deadline`() {
        #expect(preview(until: nil, leaves: [.time(start + 30 * 86400), .usage(99), .usage(99)]).line == "the leave time of a@example.com is not before --until")
    }

    // MARK: - Report

    @Test func `The report lists switches, readings, skipped accounts and the reason`() {
        h.used = [99, 100, 5]
        h.beforeRead = { [h] in if h.at(2) { h.active = a } }
        let time = { SwitchAt.timestamp(start + $0) }
        #expect(h.resume().report == """
        cswap switch report: the switch plan ended at \(time(7200)): a@example.com is active instead of c@example.com, so someone switched by hand.
          \(time(0)) a@example.com (99%) -> c@example.com (5%), skipped b@example.com (full at 100%)
          never used: b@example.com, full at 100% when last read
        """)
    }

    @Test func `The report and the status say why each account was never used`() {
        let leave = start + 3600
        let plan = SwitchPlan(steps: [a, b, c].map { .init(email: $0, leave: $0 == c ? .time(leave) : .usage(99)) }, until: planEnd, interval: 60)
        h.used = [99, nil, 100]
        let progress = h.resume(plan)
        #expect(progress.report.contains("""
          no switch was made
          never used: b@example.com, usage unknown (unavailable) when last read
          never used: c@example.com, its leave time \(SwitchAt.timestamp(leave)) has passed when last read
        """))
        #expect(progress.statusLines.dropFirst(2) == [
            "  2. b@example.com: never used, usage unknown (unavailable) when last read",
            "  3. c@example.com: never used, its leave time \(SwitchAt.timestamp(leave)) has passed when last read",
        ])
    }

    @Test func `The report says when an unused account was free`() {
        h.beforeRead = { [h] in if h.at(1) { h.active = c } }
        #expect(h.resume().report.contains("\n  never used: b@example.com, free at 5% when last read\n"))
    }

    @Test func `The status of a running plan says why an account cannot be taken now`() {
        h.used = [99, 100, 100]
        var lines: [String] = []
        h.beforeRead = { [h] in
            if h.at(1), lines.isEmpty { lines = h.store.load()?.statusLines ?? [] }
            if h.at(2) { h.active = c }
        }
        h.resume()
        #expect(lines.last == "  3. c@example.com: not used yet, full at 100% when last read, leaves at 99%")
    }

    @Test func `The report names a switch that never worked`() {
        h.used[0] = 99
        h.behaviour = Array(repeating: .fails, count: 5)
        let plan = makePlan(until: start + 300)
        #expect(h.resume(plan).report.contains("  no switch was made\n  3 failed attempts to switch to b@example.com; the last: a@example.com is still active (cswap: Keychain locked)\n"))
    }
}
