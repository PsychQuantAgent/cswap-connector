import Foundation
import Testing
@testable import CswapCore

/// Random sequences of everything that can happen to a queue. After each step the rules that must always hold are
/// checked against what the fake cswap knows, and not against what the queue has stored.
struct QueueRandomTests {
    /// Each seed gives one sequence, and a failure prints both. More of them: `CSWAP_RANDOM_SEQUENCES=2000 swift test --filter QueueRandomTests`.
    static let seeds = 23_000..<23_000 + (ProcessInfo.processInfo.environment["CSWAP_RANDOM_SEQUENCES"].flatMap(UInt64.init) ?? 40)
    static let steps = 50

    // spectra-scenario: account-queue / Whatever happens / Random sequences
    @Test(arguments: seeds)
    func `No switch without agreement, whatever happens`(seed: UInt64) {
        let world = QueueWorld(seed: seed)
        for _ in 0..<Self.steps where world.broken == nil { world.step() }
        if let broken = world.broken {
            Issue.record("\(broken)\nseed \(seed), \(world.steps.count) steps:\n\(world.steps.joined(separator: "\n"))")
        }
    }
}

private struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    /// SplitMix64.
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// The user, cswap and the time. It keeps its own account of what was agreed to.
private final class QueueWorld: @unchecked Sendable {
    /// One call of `cswap switch` by the plugin.
    struct Call { let at: Date, from: String, to: String; var worked: Date?, hasFailed = false }
    enum Act { case answer(String), launchd, other }

    let h = QueueHarness()
    private var random: SeededGenerator
    private(set) var steps: [String] = []
    private(set) var broken: String?

    // What the user has agreed to.
    private var members: Set<String> = []
    private var goesOn = false, isPaused = false
    /// The accounts that can be in use without anyone having switched by hand since the last agreement.
    private var holding: Set<String> = []
    /// Grows with every change that was carried out.
    private var changes = 0
    /// The user has resumed or set the queue after the last switch.
    private var hasResumed = false

    private var calls: [Call] = []
    private var act = Act.other
    /// A `cswap switch` that was stopped at its time limit and takes effect all the same.
    private var late: (index: Int, at: Date)?
    private var byHand = 0
    /// Where the program is stopped in this step, counted in moments, and what was stored then.
    private var stopsAfter: Int?, saved: Saved?

    /// What there is when the program is stopped: the files, and what has really happened until then.
    private struct Saved { let files: URL, isLoaded: Bool, active: String, calls: [Call], holding: Set<String>, hasResumed: Bool, runsOn: Bool }

    init(seed: UInt64) {
        random = SeededGenerator(state: seed)
        h.used = [a: 50, b: 40, c: 20]
        for (id, reset) in resetOf where h.keys.contains(id) { h.resets[id] = reset }
        h.onMoment = { [unowned self] in moment($0) }
    }

    private func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &random) < percent }
    private func pick<T>(_ values: [T]) -> T { values.randomElement(using: &random)! }
    private func fail(_ text: String) { if broken == nil { broken = text } }

    // MARK: - The checks

    private func moment(_ moment: QueueHarness.Moment) {
        // The program is stopped, and only a `cswap switch` that it had started runs on.
        if let saved, !(saved.runsOn && moment == .switched) { return }
        switch moment {
        case .switching:
            called(h.switches.last!)
            if chance(25) { h.clock += 100 }
        case .switched where h.active == calls.last!.to && calls.last!.from != calls.last!.to:
            calls[calls.count - 1].worked = h.clock
            holding = stopsAfter == nil ? [calls.last!.to] : [calls.last!.from, calls.last!.to]
            hasResumed = false
        default: break
        }
        guard let left = stopsAfter else { return }
        stopsAfter = left - 1
        if left == 0 { save(runsOn: moment == .switching) }
    }

    private func called(_ to: String) {
        let from = h.active!, now = h.clock
        switch act {
        case .other: fail("a switch to \(to) in a step that must not switch")
        case .answer(let account): if account != to { fail("the user agreed to \(account), and the switch went to \(to)") }
        case .launchd:
            if !goesOn || isPaused { fail("a switch to \(to) without an answer, which the user did not allow") }
            if !holding.contains(from) { fail("a switch from \(from), which someone took by hand") }
        }
        if !members.contains(to) { fail("a switch to \(to), which is not in the queue") }
        // What the user names is taken up to 99%, unless the queue would leave it again by itself.
        if let used = h.used[to] ?? nil, let rules = h.queue?.rules, used < (goesOn ? min(rules.leaveAt, 99) : 99) {} else { fail("a switch to \(to), which is full or would be left again") }
        let worked = calls.compactMap(\.worked)
        if let last = worked.max(), now < last + 180 { fail("two switches within \(now.timeIntervalSince(last)) s") }
        if worked.filter({ $0 > now - 3600 }).count >= 3, !hasResumed { fail("a fourth switch within an hour") }
        calls.append(Call(at: now, from: from, to: to))
        holding.formUnion([from, to])
    }

    /// Nothing is stopped and cswap answers, so after this look the queue knows everything.
    private func settle() {
        h.readable = true
        wait(301)
        _ = h.subject.show()
        guard let queue = h.queue, queue.state != .ended else { return }
        if queue.inUse.stored != h.active { fail("the queue says that \(queue.inUse.stored) is in use") }
        if queue.state == .running, !members.contains(h.active!) { fail("the queue goes on with \(h.active!), which is not in it") }
        if byHand == 0, queue.stopped?.text.contains("by hand") == true { fail("nobody has switched by hand") }
        if let call = calls.last, call.worked != nil, byHand == 0, !h.history.contains(where: { matches($0, call) }) { fail("a switch is not in the history") }
    }

    private func matches(_ record: SwitchRecord, _ call: Call) -> Bool {
        record.from.stored == call.from && record.to.stored == call.to && abs(record.at.timeIntervalSince(call.at)) < 1
    }

    /// Here nothing may hold the lock: the step has ended, or it waits for cswap. One try, so no clock decides: a Mac that
    /// is busy or sleeps changes nothing.
    private func checkLock() {
        guard FileManager.default.fileExists(atPath: h.store.folder.path) else { return }
        if h.store.withLock(waiting: 0, { true }) == nil { fail("the lock is still held") }
    }

    private func checkHistory() {
        for (index, record) in h.history.enumerated() {
            if !calls.contains(where: { matches(record, $0) && !$0.hasFailed }) { fail("the history has a switch that was never made, or has failed") }
            if h.history[..<index].contains(where: record.isSame) { fail("the history has a switch twice") }
        }
    }

    // MARK: - Steps

    func step() {
        stopsAfter = chance(20) ? Int.random(in: 0...3, using: &random) : nil
        h.readable = !chance(8)
        h.behaviour = chance(25) ? [pick([.fails, .timesOut, .worksButTimesOut])] : []
        let before = calls.count, wasByHand = byHand
        if stopsAfter == nil, chance(10) { meanwhile() }
        something()
        if let saved { restore(saved) }
        if calls.count > before, calls.last!.worked == nil, h.queue?.attempt?.failed == nil, chance(50) {
            late = (calls.count - 1, calls.last!.at + 60)
            wait(0)
        }
        stopsAfter = nil
        if calls.count > before, byHand == wasByHand { byHand = 0 }
        checkHistory()
        checkLock()
        if chance(15) { note("settle"); settle() }
    }

    private func note(_ text: String) {
        steps.append("\(Int(h.clock.timeIntervalSince(start))) s: \(text)\(stopsAfter.map { ", stopped at moment \($0)" } ?? "")\(h.readable ? "" : ", cswap cannot be read")\(h.behaviour.isEmpty ? "" : ", \(h.behaviour[0])")")
    }

    private func something() {
        if isNew, chance(60) {
            change(.set(h.keys.shuffled(using: &random), once: chance(20)))
            return change(.rules(askAt: nil, leaveAt: nil, goOn: chance(70)))
        }
        switch Int.random(in: 0..<100, using: &random) {
        case ..<28: pass()
        case ..<48: note("launchd"); launchd()
        case ..<62: answer()
        case ..<66: note("show"); _ = h.subject.show()
        case ..<71: note("a break: \(h.breakLine() ?? "nothing")")
        case ..<76: hand()
        case ..<84: dialog()
        default: change(randomChange())
        }
    }

    /// Another process does something while this one waits for cswap, which it does without the lock.
    private func meanwhile() {
        wait(301)
        h.readable = true
        h.onRead = { [unowned self] in
            note("during that read")
            checkLock()
            switch Int.random(in: 0..<4, using: &random) {
            case 0: launchd()
            case 1: answer()
            case 2: hand()
            default: change(randomChange())
            }
        }
        note("show")
        _ = h.subject.show()
        // Without a queue it reads nothing, and later reads can have the lock.
        h.onRead = nil
    }

    private func wait(_ seconds: Double) {
        h.clock += seconds
        guard let (index, at) = late, h.clock >= at else { return }
        h.active = calls[index].to
        // Counted from its start, because nobody can see when it took effect.
        calls[index].worked = calls[index].at
        hasResumed = false
        late = nil
    }

    private func pass() {
        let seconds = pick([20, 60, 120, 120, 180, 180, 180, 300, 600, 3600, 8 * 3600, 3 * 86400, 17 * 86400])
        wait(Double(seconds))
        for id in h.keys {
            if chance(50) { h.used[id] = .some(pick(id == h.active ? [50, 82, 96, 99, 99, 100] : [5, 20, 50, 50, 82, 91, 98, 99, nil] as [Double?])) }
            if let reset = h.resets[id], let reset, reset <= h.clock {
                h.used[id] = 0
                let weeks = (h.clock.timeIntervalSince(reset) / Queue.week).rounded(.down) + 1
                h.resets[id] = .some(chance(20) ? nil : reset + weeks * Queue.week)
            } else if h.resets[id] == .some(nil) || chance(3) {
                h.resets[id] = h.clock + Double(Int.random(in: 1...7, using: &random)) * 86400
            }
        }
        if chance(10) { h.keys.shuffle(using: &random) }
        if chance(20), h.resets[h.active!] != .some(nil) { h.stop(h.active!) }
        note("time passes, used \(h.keys.map { "\($0.prefix(1)) \(h.used[$0]!.map { String(Int($0)) } ?? "?")" }.joined(separator: ", "))")
    }

    private func hand() {
        let to = pick(h.keys)
        note("someone switches to \(to)")
        guard to != h.active else { return }
        // Back before anyone has seen the switch, so nobody can ever know of it.
        if let last = calls.last, last.worked != nil, last.from == to, !h.history.contains(where: { matches($0, last) }) { calls[calls.count - 1].worked = nil }
        h.active = to
        byHand += 1
    }

    private func launchd() {
        act = .launchd
        _ = h.subject.step()
        act = .other
    }

    private func answer() {
        let account = pick(h.keys)
        note("the user agrees to \(account)")
        act = .answer(account)
        let before = calls.count
        let outcome = h.subject.answer(account)
        act = .other
        if outcome == QueueSwitch.busy { fail("it has waited for its own lock") }
        if calls.count > before, saved == nil, outcome.line.hasPrefix("not switched: ") { calls[calls.count - 1].hasFailed = true }
        if outcome.exit == .switched, h.active != account { fail("said to be switched: \(outcome.line)") }
    }

    private func randomChange() -> QueueChange {
        if isPaused || h.queue?.state == .paused, chance(50) { return .resume }
        return switch Int.random(in: 0..<16, using: &random) {
        case 0..<3: .set(chance(70) ? h.keys.shuffled(using: &random) : [h.active!] + h.keys.filter { $0 != h.active }.prefix(1), once: chance(25))
        case 3..<5: .add(pick(h.keys), place: chance(50) ? 1 : nil)
        case 5: .remove(pick(h.keys))
        case 6..<8: .move(pick(h.keys), place: Int.random(in: 1...3, using: &random))
        case 8..<13: .rules(askAt: nil, leaveAt: pick([60, 90, 98, 100]), goOn: chance(85))
        case 13: .pause
        case 14: .stop
        default: .resume
        }
    }

    /// Whether `set` makes a new queue now. One that goes round once ends after a switch by hand.
    private var isNew: Bool { h.queue.map { $0.state == .ended || $0.once && !holding.contains(h.active!) } ?? true }

    private func change(_ change: QueueChange) {
        note("\(change)")
        let wasNew = isNew, outcome = h.subject.change(change)
        if outcome == QueueSwitch.busy { fail("it has waited for its own lock") }
        // What was not stored is no change, although the program was not stopped at once.
        if outcome.exit == .switched, saved == nil { changed(change, isNew: wasNew) }
    }

    private func changed(_ change: QueueChange, isNew: Bool) {
        changes += 1
        switch change {
        case .set(let accounts, _):
            members = Set(accounts)
            if isNew { goesOn = false; isPaused = false; hold() }
        case .add(let account, _): members.insert(account)
        case .remove(let account): members.remove(account)
        case .move: break
        case .rules(_, _, let goOn): goesOn = goOn ?? goesOn
        case .pause: isPaused = true
        case .resume: isPaused = false; hold()
        case .stop:
            members = []
            goesOn = false
            // The next queue does not know a switch that the stopped one has started.
            if late != nil { byHand += 1 }
        }
    }

    /// The user goes on from the account in use, and a switch that was started can still take effect.
    private func hold() {
        holding = [h.active!]
        if let last = calls.last, last.worked == nil, h.clock < last.at + 600 { holding.insert(last.to) }
        hasResumed = true
    }

    /// The tool asks, something happens or not, and the user says yes.
    private func dialog() {
        let action = pick([["action": "resume"], ["action": "rules", "goOnWithoutAnswer": true], ["action": "rules", "leaveAt": 60.0],
                           ["action": "set", "accounts": h.keys.shuffled(using: &random)], ["action": "add", "account": pick(h.keys)]] as [[String: Any]])
        let input = Data(jsonString(action).utf8), stops = stopsAfter, change = try! QueueTools.parse(input).get().0
        func isDone(_ step: ToolStep) -> Bool {
            guard case .done(let output) = step else { return false }
            return !output.isError && output.texts[0].contains("After:") && saved == nil
        }
        stopsAfter = nil
        note("the tool asks about \(jsonString(action))")
        let wasNew = isNew, first = QueueTools.change(h.subject, input: input)
        guard case .ask(let asked) = first else {
            if isDone(first) { changed(change, isNew: wasNew) }
            return
        }
        let seen = (changes: changes, active: h.active)
        if chance(60) { h.readable = true; something() }
        stopsAfter = stops
        note("yes")
        let isNewNow = isNew
        guard isDone(QueueTools.change(h.subject, input: input, answer: DialogAnswer(.yes, to: asked))) else { return }
        if seen.changes != changes, !(wasNew && isNewNow) { fail("a yes was used for a queue that the user has changed since") }
        if h.readable, seen.active != h.active { fail("a yes was used although another account is in use") }
        changed(change, isNew: isNewNow)
    }

    // MARK: - The end of a process

    private func save(runsOn: Bool) {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("queue-random-\(UUID().uuidString)")
        try! FileManager.default.copyItem(at: h.root, to: copy)
        saved = Saved(files: copy, isLoaded: h.launchctl.loaded, active: h.active!, calls: calls, holding: holding, hasResumed: hasResumed, runsOn: runsOn)
    }

    private func restore(_ saved: Saved) {
        try! FileManager.default.removeItem(at: h.root)
        try! FileManager.default.moveItem(at: saved.files, to: h.root)
        h.launchctl.loaded = saved.isLoaded
        if !saved.runsOn { (h.active, calls, holding, hasResumed) = (saved.active, saved.calls, saved.holding, saved.hasResumed) }
        self.saved = nil
    }
}
