import Foundation
import Testing
@testable import CswapCore

struct SwitchAtTests {
    static let switchCall = ["switch", to, "--json"]

    @Test func `Waits, switches once and confirms`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(97)), .result(0, usage(98)), .result(0, usage(99)), .result(0, usage(99, active: to))]))
        let outcome = h.run()
        #expect(outcome.exit == .switched)
        #expect(outcome.exit.rawValue == 0)
        #expect(outcome.line == "switched: b@example.com is now active (a@example.com reached 99%)")
        #expect(h.cswap.switches == [Self.switchCall])
        #expect(h.cswap.calls.last == Reader.listArguments)
        #expect(h.sleeps == [60, 60])
    }

    @Test func `The switch gets a longer time limit than a read`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99)), .result(0, usage(99, active: to))]))
        _ = h.run()
        #expect(h.cswap.timeouts == [5, 120, 5])
    }

    @Test func `Target full`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99, 100))]))
        let outcome = h.run()
        #expect(outcome.exit == .targetUnavailable)
        #expect(outcome.line == "not switched: a@example.com reached 99%, but b@example.com is at 100%")
        #expect(h.cswap.switches.isEmpty)
    }

    static let unknownTarget = listJSON(active: from, [Row(email: from, seven: 99), Row(email: to, seven: 5, status: "unavailable")])
    static let waitingLine = "a@example.com reached 99%; waiting until the usage of b@example.com is known"

    @Test func `A target with unknown usage is waited for, and logged once`() {
        let h = SwitchAtHarness(ScriptedCswap([
            .result(0, Self.unknownTarget), .result(0, Self.unknownTarget), .failure(.timedOut), .result(0, Self.unknownTarget),
            .result(0, usage(99)), .result(0, usage(99, active: to)),
        ]))
        #expect(h.run().exit == .switched)
        #expect(h.lines.filter { $0 == Self.waitingLine }.count == 1)
        #expect(h.sleeps == [60, 60, 60, 60])
        #expect(h.cswap.switches == [Self.switchCall])
    }

    @Test func `A target that turns out to be full ends the wait`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, Self.unknownTarget), .result(0, usage(99, 100))]))
        #expect(h.run().exit == .targetUnavailable)
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `A target whose usage stays unknown ends at until`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, Self.unknownTarget)]))
        let outcome = h.run(until: start + 90)
        #expect(outcome.exit == .untilPassed)
        #expect(outcome.line == "not switched: \(SwitchAt.timestamp(start + 90)) passed while the usage of b@example.com was unknown")
    }

    @Test func `Switched by hand while waiting`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(90)), .result(0, usage(99, active: third))]))
        let outcome = h.run()
        #expect(outcome.exit == .activeChanged)
        #expect(outcome.line == "not switched: the active account is c@example.com, not a@example.com")
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `Until defaults to the 7-day reset`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(50))]))
        let outcome = h.run(interval: 3600)
        #expect(outcome.exit == .untilPassed)
        #expect(h.clock == start + 6 * 3600)
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `Never sleeps past until`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(50))]))
        #expect(h.run(until: start + 90).exit == .untilPassed)
        #expect(h.sleeps == [60, 30])
    }

    @Test func `Failed reads are retried and reported once`() {
        let h = SwitchAtHarness(ScriptedCswap([
            .result(0, usage(98)), .failure(.timedOut), .failure(.timedOut), .result(1, "garbage"), .result(0, usage(99)), .result(0, usage(99, active: to)),
        ]))
        #expect(h.run().exit == .switched)
        #expect(h.lines.filter { $0.contains("did not answer") }.count == 1)
        #expect(h.lines.filter { $0.contains("exit code 1") }.count == 1)
        #expect(h.cswap.switches == [Self.switchCall])
    }

    @Test func `Failed reads end at until`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(98)), .failure(.timedOut)]))
        #expect(h.run().exit == .untilPassed)
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `A stale reading never switches`() {
        let stale = listJSON(active: from, [Row(email: from, seven: 100, status: "unavailable"), Row(email: to, seven: 5)])
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(98)), .result(0, stale)]))
        #expect(h.run().exit == .untilPassed)
        #expect(h.lines.contains("a@example.com unknown (unavailable), b@example.com 5%"))
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `One line per change`() {
        let h = SwitchAtHarness(ScriptedCswap([
            .result(0, usage(97)), .result(0, usage(97)), .result(0, usage(97.5)), .result(0, usage(99)), .result(0, usage(99, active: to)),
        ]))
        _ = h.run()
        #expect(h.lines.count == 5)
        #expect(h.lines[0].hasPrefix("will switch from a@example.com to b@example.com when a@example.com reaches 99%; checking every 60 s until "))
        #expect(Array(h.lines[1...3]) == [
            "a@example.com 97%, b@example.com 5%", "a@example.com 97.5%, b@example.com 5%", "a@example.com 99%, b@example.com 5%",
        ])
        #expect(h.lines[4] == "running `cswap switch b@example.com`")
    }

    // MARK: - Failed attempts

    static let busy = StubRunner.Response.result(1, #"{"schemaVersion":1,"error":{"type":"SwitchError","message":"lock\nbusy"}}"#)

    @Test func `A failed attempt is tried again after a wait, until one succeeds`() {
        let h = SwitchAtHarness(ScriptedCswap(
            [.result(0, usage(98)), .result(0, usage(99)), .result(0, usage(99)), .result(0, usage(100)), .result(0, usage(100, active: to))],
            onSwitch: [Self.busy, .result(0, "{}")]))
        let outcome = h.run()
        #expect(outcome.exit == .switched)
        #expect(outcome.line == "switched: b@example.com is now active (a@example.com reached 100%)")
        #expect(h.cswap.switches == [Self.switchCall, Self.switchCall])
        #expect(h.lines.contains("switch attempt failed: a@example.com is still active (cswap: lock busy); trying again"))
        #expect(h.sleeps == [60, 60])
    }

    @Test func `A slow attempt that worked after all is not repeated`() {
        // The switch and the read after it both time out; the next poll shows the target.
        let h = SwitchAtHarness(ScriptedCswap(
            [.result(0, usage(99)), .failure(.timedOut), .result(0, usage(99, active: to))], onSwitch: [.failure(.timedOut)]))
        #expect(h.run().exit == .switched)
        #expect(h.cswap.switches.count == 1)
        #expect(h.lines.contains("switch attempt failed: no reading, cswap did not answer within 5 s (cswap: no answer within 120 s); trying again"))
    }

    @Test func `cswap's own success report is not enough`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99)), .result(0, usage(99)), .result(0, usage(99, active: to))]))
        #expect(h.run().exit == .switched)
        #expect(h.lines.contains("switch attempt failed: a@example.com is still active; trying again"))
    }

    @Test func `The checks are repeated before every attempt`() {
        func afterFailure(_ next: String) -> (SwitchAtExit, Int) {
            let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99)), .result(0, usage(99)), .result(0, next)], onSwitch: [Self.busy]))
            return (h.run().exit, h.cswap.switches.count)
        }
        #expect(afterFailure(usage(99, active: third)) == (.activeChanged, 1))
        #expect(afterFailure(usage(99, 100)) == (.targetUnavailable, 1))
        #expect(afterFailure(usage(2)) == (.switchFailed, 1))
    }

    @Test func `Attempts that keep failing end at until`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))], onSwitch: [Self.busy]))
        let outcome = h.run(until: start + 200)
        #expect(outcome.exit == .switchFailed)
        #expect(outcome.line.hasPrefix("switch failed: tried 3 times before "))
        #expect(h.cswap.switches.count == 3)
        #expect(h.lines.filter { $0.contains("attempt failed") }.count == 1)
    }

    @Test func `Failed attempts are repeated after 1, 2, 5 and then every 10 minutes`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))], onSwitch: [Self.busy]))
        #expect(h.run(until: start + 40 * 60).exit == .switchFailed)
        #expect(h.switchTimes == [0, 1, 3, 8, 18, 28, 38].map { start + $0 * 60 })
    }

    @Test func `A long interval is not shortened by a failure`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))], onSwitch: [Self.busy]))
        _ = h.run(until: start + 3600, interval: 1500)
        #expect(h.switchTimes == [0, 1500, 3000].map { start + $0 })
    }

    @Test func `Until passing during the read after a failed attempt is a failed switch`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))], onSwitch: [Self.busy]))
        // Reads: first, after the attempt, next poll. The last one ends after `until`.
        h.beforeRead = { if h.cswap.reads == 3 { h.advance(120) } }
        let outcome = h.run(until: start + 90)
        #expect(outcome.exit == .switchFailed)
        #expect(outcome.line.hasPrefix("switch failed: tried once before "))
        #expect(h.cswap.switches.count == 1)
    }

    // MARK: - At 100 percent

    static let notStopped = "a@example.com 100%, b@example.com 5%; a@example.com shows 100%, but no request stopped by its limit was found yet"

    @Test func `At 100 percent it switches once, after the limit stopped a request`() {
        let h = SwitchAtHarness(ScriptedCswap([
            .result(0, usage(98)), .result(0, usage(100)), .result(0, usage(100)), .result(0, usage(100)), .result(0, usage(100)), .result(0, usage(100, active: to)),
        ]))
        h.beforeRead = { if h.clock == start + 180 { h.stop() } }
        let outcome = h.run(at: 100)
        #expect(outcome == SwitchAtOutcome(
            exit: .switched, line: "switched: b@example.com is now active (a@example.com reached its limit, shown as 100%)"))
        #expect(h.switchTimes == [start + 180])
        #expect(h.lines.filter { $0 == Self.notStopped }.count == 1)
        #expect(h.lines[0].hasPrefix("will switch from a@example.com to b@example.com when a@example.com reaches 100% (limit really reached); "))
        // Not at 98%, and not again once the error is known.
        #expect(h.limits.looks == 3)
    }

    @Test func `At 100 percent a shown 100 percent alone ends at until`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100))]))
        h.stop(at: start - 60)
        let outcome = h.run(at: 100)
        #expect(outcome.exit == .untilPassed)
        #expect(outcome.line.hasSuffix(" passed before a@example.com reached 100% (limit really reached)"))
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `At 100 percent a target at 99 percent is full`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100, 99))]))
        h.stop()
        let outcome = h.run(at: 100)
        #expect(outcome == SwitchAtOutcome(
            exit: .targetUnavailable, line: "not switched: a@example.com reached its limit, shown as 100%, but b@example.com is at 99%"))
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `At 100 percent the error is kept while the target is unknown and while attempts fail`() {
        let unknown = listJSON(active: from, [Row(email: from, seven: 99), Row(email: to, seven: 5, status: "unavailable")])
        let h = SwitchAtHarness(ScriptedCswap(
            [.result(0, unknown), .result(0, unknown), .result(0, unknown), .result(0, usage(99)), .result(0, usage(99)), .result(0, usage(99)), .result(0, usage(99, active: to))],
            onSwitch: [.result(1, ""), .result(0, #"{"schemaVersion":1,"switched":true}"#)]))
        h.stop()
        #expect(h.run(at: 100).exit == .switched)
        #expect(h.switchTimes == [start + 120, start + 180])
        #expect(h.limits.looks == 1)
    }

    @Test func `At 100 percent a manual switch still ends it`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100)), .result(0, usage(100, active: third))]))
        #expect(h.run(at: 100).exit == .activeChanged)
        #expect(h.cswap.switches.isEmpty)
    }

    @Test func `At 100 percent a manual switch while the logs are read ends it`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100)), .result(0, usage(100, active: third))]))
        h.stop()
        #expect(h.run(at: 100).exit == .activeChanged)
        #expect(h.cswap.switches.isEmpty)
        #expect(h.sleeps.isEmpty)
    }

    @Test func `At 100 percent unreadable logs are said once, and it waits`() throws {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100))]))
        try FileManager.default.removeItem(at: h.logs.root)
        #expect(h.run(at: 100).exit == .untilPassed)
        #expect(h.lines.filter { $0.hasSuffix("; a@example.com shows 100%, but Claude Code's session logs cannot be read, so it stays") }.count == 1)
    }

    @Test func `At 100 percent a run that launchd starts again finds the error from its registration on`() {
        let options = SwitchAtOptions(from: from, to: to, at: 100, until: start + 3600, interval: 60, dryRun: false)
        func resumed(errorAt date: Date) -> SwitchAtExit {
            let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100)), .result(0, usage(100)), .result(0, usage(100, active: to))]))
            h.advance(1800)
            h.stop(at: date)
            return h.subject.resume(options, until: start + 3600, since: start, limits: h.limits).exit
        }
        #expect(resumed(errorAt: start + 600) == .switched)
        // Never switched: the scripted list then shows a manual switch.
        #expect(resumed(errorAt: start - 600) == .activeChanged)
    }

    @Test func `At 100 percent both accounts at 100 can still be registered, because the limit was not reached`() throws {
        let options = SwitchAtOptions(from: from, to: to, at: 100, until: nil, interval: 60, dryRun: false)
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100, 100))]))
        #expect(try h.subject.check(options).get().until == start + 6 * 3600)
    }

    // MARK: - Resumed by launchd

    @Test func `A resumed run retries the first read and keeps its end time`() {
        let options = SwitchAtOptions(from: from, to: to, at: 99, until: start + 600, interval: 60, dryRun: false)
        let h = SwitchAtHarness(ScriptedCswap([
            .failure(.notFound), .failure(.timedOut), .failure(.timedOut), .failure(.timedOut), .result(0, usage(99)), .result(0, usage(99, active: to)),
        ]))
        #expect(h.subject.resume(options, until: start + 600, since: start, limits: h.limits).exit == .switched)
        #expect(h.sleeps == [60, 60, 60, 60])

        let late = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))]))
        #expect(late.subject.resume(options, until: start, since: start, limits: late.limits).exit == .untilPassed)
        #expect(late.cswap.calls.isEmpty)
    }

    @Test func `Checking before registration fixes until and starts nothing`() throws {
        let options = SwitchAtOptions(from: from, to: to, at: 99, until: nil, interval: 60, dryRun: false)
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))]))
        let checked = try #require(try? h.subject.check(options).get())
        #expect(checked.until == start + 6 * 3600)
        #expect(h.cswap.switches.isEmpty)

        let changed = SwitchAtHarness(ScriptedCswap([.result(0, usage(50, active: third))]))
        guard case .failure(let outcome) = changed.subject.check(options) else { Issue.record("expected a failure"); return }
        #expect(outcome.exit == .activeChanged)
    }

    // MARK: - Start

    @Test func `Unknown and ambiguous accounts`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(99))]))
        let unknown = h.run(to: "nobody@example.com")
        #expect(unknown.exit == .badArguments)
        #expect(unknown.line == "--to nobody@example.com is not in `cswap list`")
        #expect(h.run(from: "nobody@example.com").line == "--from nobody@example.com is not in `cswap list`")

        let twice = SwitchAtHarness(ScriptedCswap([.result(0, listJSON(active: from, [Row(email: from, seven: 9), Row(email: to, seven: 5), Row(email: to, seven: 6)]))]))
        #expect(twice.run().line == "--to b@example.com matches more than one account in `cswap list`")
        #expect(h.cswap.switches.isEmpty && twice.cswap.switches.isEmpty)
    }

    @Test func `No 7-day reset time needs until`() {
        let list = listJSON(active: from, [Row(email: from, seven: 50, sevenResets: nil), Row(email: to, seven: 5)])
        let h = SwitchAtHarness(ScriptedCswap([.result(0, list)]))
        let outcome = h.run()
        #expect(outcome.exit == .badArguments)
        #expect(outcome.line == "cswap reports no 7-day reset time for a@example.com; pass --until")
        #expect(h.run(until: start + 60).exit == .untilPassed)
    }

    @Test func `A stale first reading still gives the reset time`() {
        let stale = listJSON(active: from, [Row(email: from, seven: 100, status: "unavailable"), Row(email: to, seven: 5)])
        let h = SwitchAtHarness(ScriptedCswap([.result(0, stale)]))
        #expect(h.run().exit == .untilPassed)
        #expect(h.clock == start + 6 * 3600)
    }

    @Test func `The first read is tried three times`() {
        let h = SwitchAtHarness(ScriptedCswap([.failure(.timedOut)]))
        let outcome = h.run()
        #expect(outcome.exit == .cannotRead)
        #expect(outcome.line == "cswap did not answer within 5 s")
        #expect(h.cswap.reads == 3)
        #expect(h.sleeps == [5, 5])

        let recovers = SwitchAtHarness(ScriptedCswap([.failure(.timedOut), .result(0, usage(99)), .result(0, usage(99, active: to))]))
        #expect(recovers.run().exit == .switched)
    }

    @Test func `A missing cswap is not retried at the start`() {
        let h = SwitchAtHarness(ScriptedCswap([.failure(.notFound)]))
        #expect(h.run().exit == .cannotRead)
        #expect(h.cswap.reads == 1)
    }

    // MARK: - Dry run

    @Test(arguments: [
        (usage(99), SwitchAtExit.switched, "would switch: to b@example.com now (a@example.com 99%, b@example.com 5%)"),
        (usage(87), .wouldWait, "would keep waiting: a@example.com 87%, b@example.com 5%; it switches at 99%"),
        (Self.unknownTarget, .wouldWait, "would keep waiting: a@example.com 99%, b@example.com unknown (unavailable); it switches when the usage of b@example.com is known and below 99%"),
        (usage(99, 100), .targetUnavailable, "not switched: a@example.com reached 99%, but b@example.com is at 100%"),
        (usage(99, active: to), .activeChanged, "not switched: b@example.com is already the active account"),
    ])
    func `Dry run decides once and never switches`(list: String, exit: SwitchAtExit, line: String) {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, list)]))
        let outcome = h.run(dryRun: true)
        #expect(outcome == SwitchAtOutcome(exit: exit, line: line))
        #expect(h.cswap.calls == [Reader.listArguments])
        #expect(h.sleeps.isEmpty)
    }

    @Test func `A dry run at 100 percent does not read the logs`() {
        let h = SwitchAtHarness(ScriptedCswap([.result(0, usage(100))]))
        h.stop()
        #expect(h.run(at: 100, dryRun: true) == SwitchAtOutcome(
            exit: .wouldWait, line: "would keep waiting: a@example.com 100%, b@example.com 5%; it switches at 100% (limit really reached), so after at least one request has failed"))
        #expect(h.limits.looks == 0)
    }

    @Test func `Exit codes are distinct and documented`() {
        #expect(SwitchAtExit.allCases.map(\.rawValue) == [0, 2, 3, 4, 5, 6, 7, 8, 9])
        for code in SwitchAtExit.allCases {
            #expect(SwitchAt.usage.contains("\n  \(code.rawValue)  "), "exit code \(code.rawValue) is not in the usage text")
        }
    }
}
