import Foundation
import Testing
@testable import CswapCore

/// Readings and use on a made-up timeline that ends at `now`.
struct Timeline {
    let now = start + 24 * 3600
    var readings = UsageReadings()
    var log: UsageLog

    /// Constant use of `perMinute` units over the last 24 hours.
    init(perMinute: Double = 1) {
        log = UsageLog().starting(at: start - 3600)
        for minute in 0..<(24 * 60) { log.add(perMinute, at: (start + Double(minute) * 60).timeIntervalSince1970) }
        log = log.complete(until: now)
        log.pace = UsagePace.now(bins: log.bins())
    }

    /// The 7-day percentage of `email`, read this many minutes before `now`.
    mutating func read(_ minutesAgo: Double, _ pct: Double, _ email: String = a, resets: Date? = nil, five: Double? = nil) {
        let time = now - minutesAgo * 60
        let row = Row(email: email, five: five, seven: pct, fiveResets: SwitchAt.timestamp(now + 3 * 3600), sevenResets: SwitchAt.timestamp(resets ?? now + 5 * 86400))
        readings = readings.adding(accounts(listJSON(active: email, [row])), now: time)
    }

    var estimate: UsageEstimate? { UsageEstimate.make(readings, log, now: now) }
    func outcome(_ kind: UsageWindowKind = .sevenDay) -> UsageEstimate.Outcome? { estimate?.windows.first { $0.kind == kind }?.outcome }
}

struct UsageReadingsTests {
    func adding(_ readings: UsageReadings, _ json: String, _ minutes: Double) -> UsageReadings {
        readings.adding(accounts(json), now: start + minutes * 60)
    }

    @Test func `Equal readings are one entry`() {
        var readings = UsageReadings()
        for minute in 0..<5 { readings = adding(readings, usage(minute < 3 ? 50 : 51), Double(minute)) }
        #expect(readings.entries.map(\.sevenDay?.pct) == [50, 51])
        #expect(readings.entries.map(\.first) == [start, start + 180])
        #expect(readings.entries.map(\.last) == [start + 120, start + 240])
    }

    @Test func `Unreadable, outdated and missing readings add nothing`() {
        let stale = listJSON(active: from, [Row(email: from, seven: 50, status: "unavailable")])
        let outdated = listJSON(active: from, [Row(email: from, seven: 50, sevenResets: "2026-12-28T07:00:00+08:00")])
        for json in [stale, outdated, usage(50, active: nil)] { #expect(adding(UsageReadings(), json, 0).entries.isEmpty) }
    }

    @Test func `A reading counts for the time cswap took it`() {
        let json = #"{"accounts":[{"number":1,"email":"a@example.com","active":true,"usageStatus":"ok","usageAgeSeconds":120,"usage":{"sevenDay":{"pct":50,"resetsAt":"2027-01-01T00:00:00Z"}}}]}"#
        #expect(adding(UsageReadings(), json, 10).entries.first?.first == start + 480)
    }

    @Test func `Old entries are dropped`() {
        let readings = adding(adding(UsageReadings(), usage(50), 0), usage(5, active: to).replacingOccurrences(of: "2026-12-28T14", with: "2027-02-28T14"), 9 * 24 * 60)
        #expect(readings.entries.map(\.id.stored) == [b])
    }

    @Test func `Readings from several processes are all kept`() {
        let store = UsageStore(root: temporaryDirectory())
        DispatchQueue.concurrentPerform(iterations: 4) { index in
            store.add(accounts(usage(Double(50 + index))), now: start)
        }
        #expect(store.readings().entries.count == 4)
    }
}

struct UsageEstimateTests {
    /// 60 units, or an hour, per 1%.
    func calibrated(_ perMinute: Double = 1) -> Timeline {
        var line = Timeline(perMinute: perMinute)
        for (index, minutes) in [300.0, 240, 180, 120, 60, 0].enumerated() {
            if minutes < 300 { line.read(minutes + 0.5, Double(89 + index)) }
            line.read(max(0, minutes - 0.5), Double(90 + index))
        }
        return line
    }

    @Test func `Units per percent come from the use between changes`() throws {
        let line = calibrated()
        let units = try #require(UsageCalibration.unitsPerPercent(line.readings, line.log, AccountID(a), .sevenDay))
        #expect(abs(units - 60) < 0.5)
    }

    @Test func `Constant use gives the time of the limit`() throws {
        // 95% now, one hour per 1%: five hours left.
        guard case .reaches(let at, let earliest, let latest?) = calibrated().outcome() else { Issue.record("no time"); return }
        #expect(abs(at.timeIntervalSince(start + 29 * 3600)) < 180)
        #expect(earliest <= at && at <= latest)
    }

    @Test func `A sudden speed-up brings the limit closer`() {
        var line = calibrated()
        guard case .reaches(let before, _, _) = line.outcome() else { Issue.record("no time"); return }
        for minute in 1...30 { line.log.add(4, at: (line.now - Double(minute) * 60).timeIntervalSince1970) }
        line.log.pace = UsagePace.now(bins: line.log.bins())
        guard case .reaches(let after, _, _) = line.outcome() else { Issue.record("no time"); return }
        #expect(after.timeIntervalSince(line.now) < before.timeIntervalSince(line.now) / 2)
    }

    @Test func `A reset before the limit`() {
        var line = calibrated()
        line.readings = UsageReadings()
        for (minutes, pct) in [(200.0, 50.0), (120, 51), (60, 52)] { line.read(minutes, pct, resets: line.now + 3600) }
        #expect(line.outcome() == .notBeforeReset(earliest: nil))
        #expect(line.estimate?.text { _ in "T" } == "estimate: 7d not before its reset, at the current pace of this Mac")
    }

    @Test func `One change is not enough, unless the account was measured before`() {
        var line = Timeline()
        line.read(60, 94)
        line.read(0, 95)
        #expect(line.outcome() == .notEnoughData)
        #expect(line.estimate?.text { _ in "T" } == "estimate: 7d not enough data yet")
        line.log.calibration = [UsageCalibration.key(AccountID(a), .sevenDay): 60]
        guard case .reaches = line.outcome() else { Issue.record("no time"); return }
    }

    @Test func `Another account and a reset start over`() {
        var line = Timeline()
        for (minutes, pct, email) in [(300.0, 50.0, a), (240, 51, a), (200, 10, b), (150, 51, a), (100, 53, a)] { line.read(minutes, pct, email) }
        #expect(UsageCalibration.stretches(line.readings, .sevenDay).map(\.changes.count) == [1, 0, 1])
        #expect(UsageCalibration.unitsPerPercent(line.readings, line.log, AccountID(a), .sevenDay) == nil)

        line = Timeline()
        line.read(300, 98)
        line.read(200, 99)
        line.read(100, 1, resets: line.now + 7 * 86400)
        #expect(UsageCalibration.stretches(line.readings, .sevenDay).map(\.changes.count) == [1, 0])

        // After a reset the percentage can also be higher than before.
        line = Timeline()
        line.read(300, 2)
        line.read(100, 5, resets: line.now + 7 * 86400)
        #expect(UsageCalibration.stretches(line.readings, .sevenDay).map(\.changes.count) == [0, 0])
    }

    // spectra-scenario: account-identity / The estimate / Two keys
    @Test func `Two accounts with one email address are measured apart`() throws {
        var line = Timeline()
        for (minutes, pct, key) in [(600.0, 50.0, aHome), (500, 51, aHome), (400, 52, aHome), (300, 60, aTeam), (200, 65, aTeam), (100, 70, aTeam)] { line.read(minutes, pct, key) }
        #expect(UsageCalibration.stretches(line.readings, .sevenDay).map(\.changes.count) == [2, 2])
        let all = UsageCalibration.all(line.readings, line.log)
        let home = try #require(all[UsageCalibration.key(AccountID(aHome), .sevenDay)]), team = try #require(all[UsageCalibration.key(AccountID(aTeam), .sevenDay)])
        #expect(abs(home - 100) < 2 && abs(team - 20) < 1)
        #expect(line.estimate?.account == AccountID(aTeam))
    }

    @Test func `Readings from before take over the identity, unless two accounts have the email address`() {
        func add(_ keys: [String]) -> [String] {
            let before = adding(UsageReadings(), usage(50), 0)
            let list = listJSON(active: keys[0], keys.map { Row(email: $0, seven: 50) })
            return adding(before, list, 1).entries.map(\.id.stored)
        }
        func adding(_ readings: UsageReadings, _ json: String, _ minutes: Double) -> UsageReadings { readings.adding(accounts(json), now: start + minutes * 60) }
        #expect(add([aHome, b]) == [aHome])
        #expect(add([aHome, aTeam]) == [a, aHome])
    }

    @Test func `Changes outside the counted time are not used`() {
        var line = calibrated()
        line.log = UsageLog().starting(at: line.now + 47.5 * 3600).complete(until: line.now)
        #expect(UsageCalibration.unitsPerPercent(line.readings, line.log, AccountID(a), .sevenDay) == nil)
    }

    @Test func `A percentage that rises without local use is pointed out`() {
        var line = calibrated()
        #expect(line.estimate?.missesUse == false)
        line.readings = UsageReadings()
        for (index, minutes) in stride(from: 1200.0, through: 240, by: -60).enumerated() { line.read(minutes, Double(60 + index)) }
        for (index, minutes) in stride(from: 100.0, through: 0, by: -10).enumerated() { line.read(minutes, Double(77 + index)) }
        #expect(line.estimate?.missesUse == true)
        #expect(line.estimate?.text { _ in "T" }.hasSuffix("; probably too late, because the percentage rose more than the use on this Mac explains") == true)
    }

    @Test func `An old pace, no log, or a full window`() {
        var line = calibrated()
        #expect(UsageEstimate.make(line.readings, line.log, now: line.now + 1200)?.windows.first?.outcome == .notEnoughData)
        #expect(UsageEstimate.make(line.readings, nil, now: line.now)?.windows.first?.outcome == .notEnoughData)
        #expect(UsageEstimate.make(UsageReadings(), line.log, now: line.now) == nil)
        line.read(0, 100)
        #expect(line.outcome() == .full)
    }

    @Test func `No use now means not before the reset`() {
        #expect(Timeline(perMinute: 0).log.pace == UsagePace(rate: 0, error: 0))
        var line = Timeline(perMinute: 0)
        line.log.calibration = [UsageCalibration.key(AccountID(a), .sevenDay): 60]
        line.read(0, 95)
        #expect(line.outcome() == .notBeforeReset(earliest: nil))
    }

    @Test func `A limit that only the fast end of the range reaches before the reset is pointed out`() throws {
        // 48% left at 1% per hour lasts 48 hours, and the reset comes after 24.
        var line = calibrated()
        line.readings = UsageReadings()
        for (minutes, pct) in [(200.0, 50.0), (120, 51), (60, 52)] { line.read(minutes, pct, resets: line.now + 24 * 3600) }
        let pace = try #require(line.log.pace)
        line.log.pace = UsagePace(rate: pace.rate, error: pace.rate)
        guard case .notBeforeReset(let earliest?) = line.outcome() else { Issue.record("not pointed out"); return }
        #expect(earliest > line.now && earliest < line.now + 24 * 3600)
        #expect(line.estimate?.text { _ in "T" }
            == "estimate: 7d probably not before its reset, T at the earliest, at the current pace of this Mac")
        line.log.pace = UsagePace(rate: pace.rate, error: pace.rate / 100)
        #expect(line.outcome() == .notBeforeReset(earliest: nil))
    }

    @Test func `The range is the pace plus and minus the measured number of standard errors`() {
        var line = calibrated()
        line.log.pace = UsagePace(rate: 1.0 / 60, error: 0.1 / 60)
        guard case .reaches(let at, let earliest, let latest?) = line.outcome() else { Issue.record("no time"); return }
        let left = at.timeIntervalSince(line.now)
        #expect(abs(earliest.timeIntervalSince(line.now) - left / 1.35) < 1)
        #expect(abs(latest.timeIntervalSince(line.now) - left / 0.65) < 1)
        line.log.pace = UsagePace(rate: 1.0 / 60, error: 0.5 / 60)
        guard case .reaches(_, _, nil) = line.outcome() else { Issue.record("an end after the reset is shown"); return }
    }

    @Test func `Both windows are shown`() {
        var line = calibrated()
        line.read(0, 95, five: 30)
        #expect(line.estimate?.windows.map(\.kind) == [.fiveHour, .sevenDay])
        #expect(line.outcome(.fiveHour) == .notEnoughData)
        #expect(line.estimate?.text { _ in "T" } == "estimate: 5h not enough data yet; 7d reaches 100% about T (T to T), at the current pace of this Mac")
    }

    // MARK: - Where it is shown

    @Test func `The block shows it below the account in use only`() {
        let line = calibrated()
        let block = AccountsBlock(timeZone: taipei)
        let shown = { (active: String?) in block.render(accounts(queueList(active: active, [a: 95])), estimate: line.estimate).split(separator: "\n") }
        #expect(shown(a).count == 5)
        #expect(shown(a)[2].hasPrefix("    estimate: 7d reaches 100% about 12-29 "))
        #expect(shown(b).count == 4)
        #expect(shown(nil).count == 4)
    }

    /// The estimate must never reach what decides or carries out a switch.
    // spectra-scenario: usage-estimate / A queue goes on without an answer / What decides does not know the estimate
    @Test func `Nothing that decides a switch knows the estimate`() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources/CswapCore")
        for file in ["SwitchDecision", "SwitchAt", "SwitchAtOptions", "AccountSwitcher", "RetryWait", "LeaveRule", "Queue", "QueueLook", "QueueReasons", "QueueSwitch", "QueueChange", "QueueStore", "QueueAgent", "SwitchAtQueue", "RecordedRules", "LimitErrors"] {
            let text = try String(contentsOf: sources.appendingPathComponent("\(file).swift"), encoding: .utf8)
            for name in ["UsageEstimate", "UsagePace", "UsageTracker", "UsageStore", "UsageLog", "UsageCalibration", "onRead"] {
                #expect(!text.contains(name), "\(name) in \(file).swift")
            }
        }
    }

    // MARK: - The tracker

    @Test func `A session start waits for the logs only when the last pace is old`() {
        let store = UsageStore(root: temporaryDirectory())
        let waits = Waits()
        let tracker = UsageTracker(root: store.root) { { waits.add($0) } }
        _ = tracker.estimate(quick: true) {}
        #expect(waits.all == [UsageTracker.hookWait])
        try! JSONEncoder().encode(UsageLog().starting(at: Date()).complete(until: Date())).write(to: store.root.appendingPathComponent("usage-log.json"))
        _ = tracker.estimate(quick: true) {}
        #expect(waits.all == [UsageTracker.hookWait])
        _ = tracker.estimate(quick: false) {}
        #expect(waits.all == [UsageTracker.hookWait, UsageTracker.toolWait])
    }

    // spectra-scenario: switch-at / Another account is in use / Its estimate is left out
    @Test func `The status has only the estimate of its own account`() {
        let tracker = UsageTracker(root: temporaryDirectory()) { { _ in } }
        tracker.record(accounts(listJSON(active: from, [Row(email: from, seven: 50, sevenResets: SwitchAt.timestamp(Date() + 86400)), Row(email: to)])))
        #expect(tracker.statusLine(AccountID(from), "x")?.hasPrefix("x: ") == true)
        #expect(tracker.statusLine(AccountID(to), "x") == nil)
    }

    final class Waits: @unchecked Sendable {
        private let lock = NSLock()
        private var seconds: [TimeInterval] = []
        func add(_ value: TimeInterval) { lock.withLock { seconds.append(value) } }
        var all: [TimeInterval] { lock.withLock { seconds } }
    }

    @Test func `A program that hangs is not waited for longer than allowed`() {
        let begun = ContinuousClock.now
        DetachedProcess.start("/bin/sleep", ["3"])(0.2)
        #expect(ContinuousClock.now - begun < .seconds(2))
        DetachedProcess.start("/nonexistent", [])(5)
        #expect(ContinuousClock.now - begun < .seconds(2))
    }
}
