import Foundation
import Testing
@testable import CswapCore

/// When cswap is read again: 10 minutes, 2 minutes from 15 points before a percentage that matters, 1 minute from 5 points.
struct LookTimesTests {
    let h = QueueHarness(), hour: TimeInterval = 3600, day: TimeInterval = 86400

    init() { h.resets = [a: start + 6 * day, b: start + 6.5 * day, c: start + 6.9 * day] }

    private func wait(_ used: Double, _ change: (inout Queue) -> Void = { _ in }) -> TimeInterval {
        h.used[a] = used
        var queue = Queue([a, b, c], inUse: a, now: start).noting(h.list, start, line: nil).queue
        change(&queue)
        return queue.lookWait(start)
    }

    // spectra-scenario: account-queue / The distance to the next percentage / Three steps
    @Test func `The wait is shorter near a percentage that matters`() {
        // Asked at 80, 95 and 98.
        for (used, seconds) in [(10.0, 600.0), (64.9, 600), (65, 120), (74.9, 120), (75, 60), (79.9, 60), (80, 120), (89.9, 120), (90, 60), (97, 60), (98, 600), (99, 600)] {
            #expect(wait(used) == seconds, "\(used)")
        }
        for (distance, seconds) in [(nil, 600.0), (15.1, 600), (15, 120), (5.1, 120), (5, 60), (0, 60)] as [(Double?, TimeInterval)] {
            #expect(LookTimes.wait(distance) == seconds)
        }
    }

    // spectra-scenario: account-queue / The distance to the next percentage / What counts
    @Test func `Every percentage that can matter counts, and no other one`() {
        // Where a queue that goes on leaves the account, until it has been left.
        #expect(wait(99) { $0.rules.goOnWithoutAnswer = true } == 60)
        #expect(wait(60) { $0.rules.goOnWithoutAnswer = true; $0.rules.leaveAt = 62 } == 60)
        // A limit of its own takes the place of 98.
        #expect(wait(50) { $0.limits = [AccountLimits.Entry(account: $0.inUse, always: AccountLimit(53))] } == 60)
        // Its 5 hours, unless they reset soon.
        h.five[a] = (92, start + 3 * hour)
        #expect(wait(10) == 60)
        h.five[a] = (92, start + hour / 2)
        #expect(wait(10) == 600)
        h.five = [:]
        // In the last hour nothing is asked about the week.
        h.resets[a] = start + hour / 2
        #expect(wait(79) == 600 && wait(79) { $0.rules.goOnWithoutAnswer = true } == 600 && wait(96) { $0.rules.goOnWithoutAnswer = true } == 60)
        // Unless the account has a limit for that hour.
        let own = AccountLimit(80, lastHour: 95)
        #expect(wait(94) { $0.limits = [AccountLimits.Entry(account: $0.inUse, always: own)] } == 60)
        #expect(wait(94) { $0.limits = [AccountLimits.Entry(account: $0.inUse, always: AccountLimit(80))] } == 600)
        h.resets[a] = start + 6 * day
        #expect(wait(10) { $0.accounts[0].used7d = nil } == 120)
        #expect(wait(79) { $0.every = 300 } == 300)
    }

    // spectra-scenario: account-queue / The distance to the next percentage / Breaks
    @Test func `The hooks read by the same times`() {
        h.used[a] = 50
        h.set()
        _ = h.breakLine()
        var minutes: [Double] = []
        for minute in 1...40 {
            h.pass(minutes: 1)
            h.used[a] = [20: 68, 30: 77][minute] ?? h.used[a]!
            let before = h.reads
            _ = h.breakLine()
            if h.reads > before { minutes.append(Double(minute)) }
        }
        #expect(minutes == [10, 20, 22, 24, 26, 28, 30, 31, 32, 33, 34, 35, 36, 37, 38, 39, 40])
    }

    // spectra-scenario: account-queue / The distance to the next percentage / In the background
    @Test func `A look of launchd that is not due reads nothing`() {
        h.used[a] = 50
        h.set { $0.rules.goOnWithoutAnswer = true }
        var minutes: [Int] = []
        for minute in 0...24 {
            // launchd is not exact.
            h.clock = start + Double(minute) * 60 + (minute.isMultiple(of: 2) ? 0 : -2)
            if minute == 10 { h.used[a] = 84 }
            if minute == 20 { h.used[a] = 94 }
            let before = h.reads
            #expect(!h.subject.step())
            if h.reads > before { minutes.append(minute) }
        }
        #expect(minutes == [0, 10, 12, 14, 16, 18, 20, 21, 22, 23, 24])
        h.used[a] = 98
        h.pass(minutes: 1)
        _ = h.subject.step()
        #expect(h.switches == [b])
    }

    @Test func `A question is asked from a usage that is stored when cswap fails`() {
        h.used[a] = 79
        h.set()
        _ = h.breakLine()
        h.subject.note({ h.used[a] = 81; return h.list }())
        h.pass(minutes: 5)
        h.readable = false
        #expect(h.breakLine()?.contains("has used 81%") == true)
        let reads = h.reads
        for _ in 1...9 { h.pass(minutes: 1); _ = h.breakLine() }
        #expect(h.reads == reads)
    }

    // spectra-scenario: account-queue / The distance to the next percentage / Others read all the time
    @Test(arguments: [nil, 3600.0]) func `Readings of others do not keep a switch away`(interval: Double?) {
        h.used[a] = 50
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: interval, dryRun: false)).exit == .switched)
        h.used[a] = 97
        let every = interval ?? 60
        for look in 1...2 {
            h.clock = start + Double(look) * every - 30
            h.subject.note(h.list)
            h.clock = start + Double(look) * every
            _ = h.subject.step()
        }
        #expect(h.switches == [b] && h.queue?.state == .ended)
    }

    /// The same where the 5 hours, the limit itself or a clock that went back decides.
    @Test(arguments: ["5 hours", "limit", "clock"]) func `Readings of others do not keep a switch away in the other cases either`(reason: String) {
        h.used[a] = 30
        h.set { $0.rules.goOnWithoutAnswer = true; if reason == "limit" { $0.rules.leaveAt = 100 } }
        _ = h.subject.step()
        switch reason {
        case "5 hours": h.five[a] = (98.5, start + 4 * hour)
        case "limit":
            h.used[a] = 99
            h.stop(a)
        default:
            h.used = [a: 98.5, b: 100, c: 100]
            h.clock = start + day
            _ = h.subject.step()
            h.clock = start
            h.used[b] = 10
        }
        for _ in 1...2 {
            h.pass(minutes: 0.5)
            h.subject.note(h.list)
            h.pass(minutes: 0.5)
            _ = h.subject.step()
        }
        #expect(h.switches == [b])
    }

    // spectra-scenario: account-queue / The distance to the next percentage / After a failed switch
    @Test func `After a failed switch that is not needed any more, the usual times hold`() {
        h.five[a] = (98, start + 2 * hour)
        h.used[a] = 30
        h.behaviour = [.fails]
        h.set { $0.rules.goOnWithoutAnswer = true }
        _ = h.subject.step()
        #expect(h.queue?.attempt?.failed != nil && h.switches == [b])
        h.five[a] = (1, start + 7 * hour)
        h.pass(minutes: 121)
        _ = h.subject.step()
        let before = h.reads
        for _ in 1...30 { h.pass(minutes: 1); _ = h.subject.step() }
        #expect(h.reads == before + 3)
    }

    // MARK: - Reads in the background

    // spectra-scenario: cswap-reader / A busy Mac / 30 seconds for a look
    @Test func `Reads that no one waits for have 30 seconds`() {
        final class Slow: CommandRunner, @unchecked Sendable {
            var timeouts: [TimeInterval] = []
            func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult { timeouts.append(timeout); throw CommandFailure.timedOut }
        }
        let cswap = Slow(), reader = Reader(runner: cswap, platformSupported: true)
        #expect(reader.accounts() == .failure(.timedOut) && reader.inBackground.accounts() == .failure(.timedOutInBackground))
        #expect(cswap.timeouts == [5, 30])
        #expect(ReaderFailure.timedOutInBackground.message == "cswap did not answer within 30 s" && ReaderFailure.timedOutInBackground.mayPass)
    }

    // spectra-scenario: cswap-reader / A busy Mac / The result of a switch
    // spectra-scenario: cswap-reader / A busy Mac / Due when it is registered
    @Test func `A look has 30 seconds for each of its reads, also after a switch`() {
        final class Spy: CommandRunner, @unchecked Sendable {
            let h: QueueHarness
            var lists: [TimeInterval] = []
            init(_ h: QueueHarness) { self.h = h }
            func run(_ executable: String, _ arguments: [String], timeout: TimeInterval) throws -> CommandResult {
                if arguments.first == "list" { lists.append(timeout) }
                return try h.run(executable, arguments, timeout: timeout)
            }
        }
        h.used[a] = 98
        h.set { $0.rules.goOnWithoutAnswer = true }
        func subject(_ h: QueueHarness, _ spy: Spy) -> QueueSwitch {
            let s = h.subject
            return QueueSwitch(store: s.store, reader: Reader(runner: spy, platformSupported: true), switcher: s.switcher, agent: s.agent, old: s.old, reports: s.reports, logs: s.logs, announce: s.announce, now: { h.clock })
        }
        let spy = Spy(h)
        _ = subject(h, spy).step()
        #expect(spy.lists == [30, 30, 30] && h.switches == [b])

        // For the switch that is made while the user registers it, they wait.
        let other = QueueHarness(), waiting = Spy(other)
        other.used[a] = 99
        #expect(subject(other, waiting).register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: nil, dryRun: false)).line.hasPrefix("ended at once: "))
        #expect(!waiting.lists.isEmpty && waiting.lists.allSatisfy { $0 == 5 }, "\(waiting.lists)")

        // The same for a switch that the user agrees to.
        let third = QueueHarness(), answered = Spy(third)
        third.set()
        #expect(subject(third, answered).answer(b).exit == .switched)
        #expect(answered.lists.count > 1 && answered.lists.allSatisfy { $0 == 5 }, "\(answered.lists)")
    }

    // spectra-scenario: account-queue / A slow background look / A command of the user meanwhile
    @Test func `The user need not wait for a look, and it does not undo what they did`() {
        h.used[a] = 98
        h.set { $0.rules.goOnWithoutAnswer = true }
        var outcome: SwitchAtOutcome?
        h.onRead = { h.onRead = nil; outcome = h.subject.run(["pause"]) }
        #expect(!h.subject.step())
        #expect(outcome?.exit == .switched && h.switches.isEmpty && h.queue?.state == .paused, "\(String(describing: outcome))")
    }

    // spectra-scenario: account-queue / A slow background look / Another reading meanwhile
    @Test func `A reading of someone else during the read does not stop the look`() {
        h.used[a] = 98
        h.set { $0.rules.goOnWithoutAnswer = true }
        h.onRead = { [h] in
            h.onRead = nil
            h.clock += 5
            h.subject.note(h.list)
        }
        #expect(!h.subject.step())
        #expect(h.switches == [b])

        // When the look is not due any more, it does not read again: the lock would keep the user waiting.
        let early = QueueHarness()
        early.used[a] = 50
        early.set { $0.rules.goOnWithoutAnswer = true }
        early.onRead = { [early] in
            early.onRead = nil
            early.subject.note(early.list)
        }
        let before = early.reads
        #expect(!early.subject.step())
        #expect(early.reads == before + 1)

        // When the week has ended meanwhile, the list is from before that.
        let other = QueueHarness()
        other.resets = [a: start + 60, b: start + 2 * day, c: start + 3 * day]
        other.used[a] = 98
        other.set { $0.rules.goOnWithoutAnswer = true }
        other.onRead = { [other] in
            other.onRead = nil
            other.clock = start + 120
            other.resets[a] = start + 60 + 7 * day
            other.used[a] = 0
            other.subject.note(other.list)
        }
        #expect(!other.subject.step())
        #expect(other.switches.isEmpty && other.queue?.current?.used7d == 0)
    }

    // spectra-scenario: account-queue / A slow background look / A login meanwhile
    @Test func `An older list does not bring back a login that is in order, nor its reminder`() {
        h.used[a] = 50
        h.set { $0.rules.goOnWithoutAnswer = true }
        h.expired = [b]
        #expect(h.breakLine() != nil)
        _ = h.subject.step()
        h.pass(minutes: 11)
        h.onRead = { [h] in
            h.onRead = nil
            h.expired = []
            #expect(h.breakLine("s2") == nil)
        }
        _ = h.subject.step()
        #expect(h.queue?.accounts[1].needsLogin != true)
        for _ in 1...12 { h.pass(minutes: 1); #expect(h.breakLine("s3") == nil) }

        // The other way round: what was told is not told again.
        h.onRead = { [h] in
            h.onRead = nil
            h.expired = [b]
            #expect(h.breakLine("s2") != nil)
        }
        h.pass(minutes: 11)
        _ = h.subject.step()
        for _ in 1...30 { h.pass(minutes: 1); _ = h.subject.step(); #expect(h.breakLine("s3") == nil) }
    }

    @Test func `An older list is not used either when the look is still due`() {
        h.used = [a: 98.5, b: 50, c: 100]
        h.set { $0.rules.goOnWithoutAnswer = true }
        h.expired = [b]
        #expect(h.breakLine() != nil)
        _ = h.subject.step()
        h.pass(minutes: 11)
        h.onRead = { [h] in
            h.onRead = nil
            h.used[b] = 100
            h.expired = []
            h.subject.note(h.list)
        }
        _ = h.subject.step()
        #expect(h.queue?.accounts[1].needsLogin != true && h.switches.isEmpty)

        // A new switch from another account, set during the read.
        let other = QueueHarness()
        func register(from: String) -> SwitchAtExit {
            other.subject.register(SwitchAtOptions(from: from, to: b, at: 95, until: start + day, interval: 60, dryRun: false)).exit
        }
        other.used[a] = 50
        #expect(register(from: a) == .switched)
        other.pass(minutes: 2)
        other.onRead = { [other] in
            other.onRead = nil
            other.active = c
            _ = other.subject.cancel()
            #expect(register(from: c) == .switched)
        }
        _ = other.subject.step()
        #expect(other.queue?.state == .running && other.queue?.inUse.email == c, "\(String(describing: other.queue?.stopped))")
    }

    // spectra-scenario: account-queue / A slow background look / The target is back
    @Test(arguments: [false, true]) func `A switch does not end because of an older list`(isReadByOthers: Bool) {
        h.used[a] = 50
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: nil, dryRun: false)).exit == .switched)
        h.used[a] = 96
        h.missing = [b]
        h.pass(minutes: 11)
        h.onRead = { [h] in
            h.onRead = nil
            h.missing = []
            if isReadByOthers { h.subject.note(h.list) }
        }
        _ = h.subject.step()
        #expect(h.switches == [b], "\(String(describing: h.queue?.stopped))")
    }

    // spectra-scenario: account-queue / A slow background look / A switch of the user meanwhile
    @Test func `A switch that the user agreed to during the read is not taken for one by hand`() {
        h.used[a] = 90
        h.set { $0.rules.goOnWithoutAnswer = true }
        h.onRead = { h.onRead = nil; #expect(h.subject.answer(c).exit == .switched) }
        #expect(!h.subject.step())
        #expect(h.queue?.state == .running && h.queue?.inUse.email == c && h.switches == [c], "\(String(describing: h.queue?.stopped))")
    }

    @Test func `The end and an open result do not wait for the next look`() {
        h.used[a] = 50
        h.set { $0.rules.goOnWithoutAnswer = true }
        _ = h.subject.step()
        var queue = h.queue!
        #expect(!queue.isStepDue(h.clock + 60))
        queue.until = h.clock + 30
        #expect(queue.isStepDue(h.clock + 60) && !queue.isStepDue(h.clock + 20))
        queue.until = nil
        queue.attempt = Queue.Attempt(from: queue.inUse, to: queue.accounts[1].id, at: h.clock, why: "", by: .queue, toUsed: "", limits: LimitErrors())
        #expect(queue.isStepDue(h.clock + 60))
        queue.attempt?.failed = "no"
        #expect(!queue.isStepDue(h.clock + 60))
    }

    // spectra-scenario: account-queue / A slow background look / A switch by hand meanwhile
    @Test func `The accounts are read again right before a switch`() {
        h.used[a] = 98
        h.set { $0.rules.goOnWithoutAnswer = true }
        h.onRead = { h.active = c }
        #expect(!h.subject.step())
        #expect(h.switches.isEmpty && h.queue?.state == .paused && h.reads == 2)
    }

    // MARK: - switch-at

    // spectra-scenario: switch-at / The time between two reads / Without an interval
    @Test func `switch-at reads more often near its percentage`() {
        let h = SwitchAtHarness(ScriptedCswap([50, 79, 84, 93, 94, 99, 99].map { .result(0, usage($0)) } + [.result(0, usage(99, active: to))]))
        let options = SwitchAtOptions(from: from, to: to, at: 99, until: nil, interval: nil, dryRun: false)
        let outcome = h.subject.run(options, limits: h.limits)
        #expect(outcome.exit == .switched && h.sleeps == [600, 600, 120, 120, 60], "\(h.sleeps) \(outcome)")
        #expect(h.lines.first?.contains("checking every 1 to 10 minutes, more often near that, until") == true)
    }

    // spectra-scenario: switch-at / The time between two reads / A registered one in the background
    @Test func `A registered switch without an interval starts every minute`() throws {
        h.used[a] = 50
        #expect(h.subject.register(SwitchAtOptions(from: a, to: b, at: 95, until: start + day, interval: nil, dryRun: false)).exit == .switched)
        let plist = try #require(PropertyListSerialization.propertyList(from: Data(contentsOf: h.agent.plistURL), format: nil) as? [String: Any])
        #expect(plist["StartInterval"] as? Int == 60 && h.queue?.every == nil)
        let before = h.reads
        h.pass(minutes: 5)
        _ = h.subject.step()
        #expect(h.reads == before)
        h.pass(minutes: 5)
        _ = h.subject.step()
        #expect(h.reads == before + 1)
        // Its end does not wait for a read.
        h.clock = start + day
        _ = h.subject.step()
        #expect(h.queue?.state == .ended)
    }
}
