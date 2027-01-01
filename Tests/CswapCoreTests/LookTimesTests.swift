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
        #expect(h.reads <= reads + 1)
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

    // spectra-scenario: account-queue / A slow background look / A command of the user meanwhile
    @Test func `The user need not wait for a look, and it does not undo what they did`() {
        h.used[a] = 98
        h.set { $0.rules.goOnWithoutAnswer = true }
        var outcome: SwitchAtOutcome?
        h.onRead = { h.onRead = nil; outcome = h.subject.run(["pause"]) }
        #expect(!h.subject.step())
        #expect(outcome?.exit == .switched && h.switches.isEmpty && h.queue?.state == .paused, "\(String(describing: outcome))")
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
