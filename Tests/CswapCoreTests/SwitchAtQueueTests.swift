import Foundation
import Testing
@testable import CswapCore

/// `switch-at --background` as a queue of two accounts that goes round once.
struct SwitchAtQueueTests {
    let h = QueueHarness()

    func register(at percent: Double = 95, until: Date = start + 6 * 3600) -> SwitchAtOutcome {
        h.subject.register(SwitchAtOptions(from: a, to: b, at: percent, until: until, interval: 60, dryRun: false))
    }

    // spectra-scenario: switch-at / Registered in the background / It ends with its switch
    @Test func `It switches once, reports and leaves nothing with launchd`() throws {
        let outcome = register()
        #expect(outcome.exit == .switched && outcome.line.hasPrefix("registered: "))
        #expect(h.agent.isRegistered && h.breakLine() == nil)
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty)
        h.used[a] = 95
        h.pass(minutes: 1)
        h.subject.runStep()
        #expect(h.switches == [b] && h.notices.count == 1)
        #expect(!h.agent.isRegistered && !h.launchctl.loaded)
        let reports = h.reports.take()
        #expect(reports.count == 1 && reports[0].contains("switched: \(b) is now active, because \(a) had used 95%"))
        #expect(h.subject.status().hasPrefix("nothing is registered; the last one ended with:\n  switched: "))
    }

    // spectra-scenario: switch-at / Second registration / A queue is there already
    @Test func `While there is a queue nothing is registered`() {
        h.set()
        let before = h.queue
        let outcome = register()
        #expect(outcome.exit == .agentFailed && outcome.line.contains("\(a), \(b), \(c)"))
        #expect(h.queue == before && !h.agent.isRegistered)
    }

    @Test func `Only one, and no queue beside it`() {
        _ = register()
        let before = h.queue
        #expect(register(at: 90).exit == .agentFailed)
        #expect(h.subject.change(.set([a, c], once: false)).exit == .badArguments)
        #expect(h.subject.change(.pause).exit == .badArguments)
        #expect(h.subject.answer(b).exit == .activeChanged)
        #expect(h.queue?.rules == before?.rules && h.queue?.emails == [a, b])
    }

    // spectra-scenario: switch-at / Cancel / Cancelled and gone
    @Test func `Cancelled and gone`() {
        _ = register()
        #expect(h.subject.status().hasPrefix("registered: from \(a) to \(b) at 95%"))
        let outcome = h.subject.cancel()
        #expect(outcome.exit == .switched && outcome.line.hasPrefix("cancelled: "))
        #expect(!h.agent.isRegistered)
        #expect(h.subject.status().hasPrefix("nothing is registered"))
        #expect(h.subject.cancel().line == "nothing is registered")
        #expect(register().exit == .switched)
    }

    // spectra-scenario: switch-at / Nothing is registered / Not asked for
    // spectra-scenario: switch-at / Nothing is registered / Shown below the switch
    @Test func `The status shows the estimate only below a registered switch`() {
        var asked = 0
        func status() -> String { h.subject.status { account, name in asked += 1; return account == AccountID(a) && name == a ? "estimate: full at 14:00" : nil } }
        #expect(status() == "nothing is registered" && asked == 0)
        _ = register()
        let reads = h.reads
        #expect(status().hasSuffix("\nestimate: full at 14:00") && asked == 1)
        #expect(h.reads == reads)
    }

    @Test func `Cancel leaves a queue alone and names a job that did not stop`() {
        h.set()
        #expect(h.agent.register() == nil)
        #expect(h.subject.cancel().line == "nothing is registered")
        #expect(h.queue?.state == .running && h.agent.isRegistered)
        let other = QueueHarness()
        _ = other.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false))
        other.launchctl.bootoutWorks = false
        #expect(other.subject.cancel().exit == .agentFailed)
    }

    @Test func `A switch that is due already is made at once`() {
        h.used[a] = 96
        #expect(register().line.hasPrefix("ended at once: switched: \(b) is now active"))
        #expect(h.switches == [b] && !h.agent.isRegistered)
    }

    @Test func `Without launchd nothing stays`() {
        h.launchctl.bootstrapExit = 5
        #expect(register().exit == .agentFailed)
        #expect(h.store.read() == .none && !h.agent.isRegistered)
    }

    // spectra-scenario: switch-at / It cannot be stored / The file of an ended one
    @Test func `What cannot be stored is not called registered`() throws {
        _ = register()
        _ = h.subject.cancel()
        let folder = h.store.folder.path
        #expect(chmod(folder, 0o500) == 0)
        defer { chmod(folder, 0o700) }
        let outcome = register()
        #expect(outcome.exit == .agentFailed && outcome.line.contains("cannot be stored"))
        #expect(h.queue?.state == .ended && !h.agent.isRegistered && !h.launchctl.loaded)
    }

    // spectra-scenario: switch-at / launchd refuses it / Tried and then refused
    @Test func `A switch that was tried before launchd refused is not forgotten`() {
        h.used[a] = 97
        h.behaviour = [.timesOut]
        h.launchctl.bootstrapExit = 5
        let outcome = register()
        #expect(outcome.exit == .agentFailed && outcome.line.contains("switch to \(b)") && outcome.line.contains("not known whether"))
        #expect(h.switches == [b] && h.history.map(\.to.stored) == [b] && h.store.read() == .none)
        h.set()
        h.pass(minutes: 2)
        #expect(h.subject.answer(c).line.contains("less than 3 minutes ago"))
        h.pass(minutes: 2)
        #expect(h.subject.answer(c).exit == .switched)
    }

    @Test func `A switch that failed for certain is named, but does not count`() {
        h.used[a] = 97
        h.behaviour = [.fails]
        h.launchctl.bootstrapExit = 5
        #expect(register().line.contains("the switch to \(b) failed: "))
        #expect(h.history.isEmpty)
    }

    // spectra-scenario: switch-at / Nobody knows whether it worked, three times / In the background
    @Test func `After three attempts with an unknown result it ends in the background too`() {
        func run() -> [Double] {
            let from = h.clock, before = h.switches.count
            nonisolated(unsafe) var times: [Double] = []
            h.onSwitch = { times.append(h.clock.timeIntervalSince(from)) }
            h.behaviour = Array(repeating: .timesOut, count: 20)
            #expect(register(until: from + 6 * 3600).line.hasPrefix("registered: "))
            for _ in 0..<120 where h.queue?.state == .running { h.pass(minutes: 1); h.subject.runStep() }
            #expect(h.switches.count == before + 3 && h.queue?.state == .ended && !h.agent.isRegistered)
            return times
        }
        func hasReport() -> Bool {
            let report = h.reports.take().joined()
            return report.hasPrefix(EndReports.heading) && report.contains("`cswap switch` for \(b) was started 3 times within an hour without a known result")
        }
        h.used[a] = 97
        let times = run()
        #expect(times.count == 3 && hasReport())
        // Only when the next one would be due.
        #expect(h.clock.timeIntervalSince(start) >= (times.last ?? 0) + 300, "\(times) \(h.clock)")
        // The user has set up a new one, so that one has its own three.
        h.pass(minutes: 5)
        #expect(run().count == 3 && hasReport())
    }

    @Test(arguments: [300.0, 1800])
    func `A clock that goes back does not take the limit away`(seconds: Double) {
        _ = register()
        h.clock -= seconds
        h.used[a] = 97
        h.behaviour = Array(repeating: .timesOut, count: 20)
        for _ in 0..<120 where h.queue?.state == .running { h.pass(minutes: 1); h.subject.runStep() }
        #expect(h.switches.count == 3 && h.queue?.state == .ended)
    }

    // spectra-scenario: switch-at / The clock goes back while the limit is waited for / A registered switch after the clock went back
    @Test(arguments: [20.0, 1800], [false, true])
    func `A limit error after the clock was set back counts`(seconds: Double, isSeenFirst: Bool) {
        h.used[a] = 100
        #expect(register(at: 100).line.hasPrefix("registered: "))
        h.pass(minutes: 5)
        h.subject.runStep()
        h.clock -= 300 + seconds
        if isSeenFirst { h.subject.runStep() }
        h.clock += 10
        h.stop(a)
        h.pass(minutes: 1)
        h.subject.runStep()
        #expect(h.switches == [b])
    }

    // spectra-scenario: account-queue / Limit at night / The clock goes back
    @Test func `A queue counts a limit error after the clock was set back`() {
        h.set { $0.rules.leaveAt = 100 }
        h.used[a] = 100
        _ = h.subject.step()
        h.clock -= 1800
        _ = h.subject.step()
        h.pass(minutes: 2)
        h.stop(a)
        _ = h.subject.step()
        #expect(h.switches == [b])
    }

    // spectra-scenario: switch-at / Nobody knows whether it worked, three times / Two at the same time
    @Test func `One in the background and one in a terminal have three attempts together`() {
        h.used[a] = 50
        #expect(register().line.hasPrefix("registered: "))
        h.used[a] = 97
        h.behaviour = Array(repeating: .timesOut, count: 20)
        let outcome = SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { h.clock }, sleep: { h.clock += $0; h.subject.runStep() }, log: { _ in }, store: h.store)
            .run(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3 * 3600, interval: 60, dryRun: false), limits: LimitErrorSearch(folder: h.logs.folder))
        for _ in 0..<30 where h.queue?.state == .running { h.pass(minutes: 1); h.subject.runStep() }
        #expect(outcome.exit == .switchFailed && outcome.line.contains("3 times within an hour"), "\(outcome.line)")
        #expect(h.switches.count == 3 && h.queue?.state == .ended && !h.agent.isRegistered)
    }

    @Test func `The status says that the result is not known`() {
        h.used[a] = 97
        h.behaviour = Array(repeating: .timesOut, count: 20)
        _ = register()
        for _ in 0..<10 { h.pass(minutes: 1); h.subject.runStep() }
        #expect(h.switches.count == 3 && h.queue?.state == .running)
        #expect(h.subject.show().text.contains("The result of the last switch is not known. It is tried again, until there are 3 of these within an hour."), "\(h.subject.show().text)")
    }

    @Test func `Certain failures do not end it in the background`() {
        h.used[a] = 97
        h.behaviour = Array(repeating: .fails, count: 20)
        _ = register()
        for _ in 0..<60 { h.pass(minutes: 1); h.subject.runStep() }
        #expect(h.switches.count > 5 && h.queue?.state == .running && h.agent.isRegistered)
    }

    @Test func `It ends when it can no longer be made`() {
        func end(_ change: (QueueHarness) -> Void) -> String {
            let h = QueueHarness()
            _ = h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + 3600, interval: 60, dryRun: false))
            change(h)
            h.pass(minutes: 2)
            h.subject.runStep()
            #expect(h.switches.isEmpty && !h.agent.isRegistered)
            return h.reports.take().joined()
        }
        #expect(end { $0.active = c }.contains("not switched: the active account is \(c), not \(a)"))
        #expect(end { $0.pass(minutes: 60) }.contains("passed before \(a) reached 95%"))
        #expect(end { $0.used = [a: 95, b: 99] }.contains("but \(b) is at 99%"))
        #expect(end { $0.used[a] = 95; $0.missing = [b] }.contains("is no longer in cswap"))
    }

    @Test func `The percentage holds exactly, also in the last hour`() {
        h.resets[a] = start + 50 * 60
        h.used[a] = 95
        #expect(register().line.hasPrefix("ended at once: "))
    }

    @Test func `The end time passes also while cswap cannot be read`() {
        _ = register(until: start + 3600)
        h.readable = false
        h.pass(minutes: 61)
        h.subject.runStep()
        #expect(h.queue?.state == .ended && !h.agent.isRegistered)
    }
}
