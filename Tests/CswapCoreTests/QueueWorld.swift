import Foundation
@testable import CswapCore

struct SeededGenerator: RandomNumberGenerator {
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

/// The user, cswap and the time, for `QueueRandomTests`. It keeps its own account of what was agreed to.
final class QueueWorld: @unchecked Sendable {
    /// One call of `cswap switch` by the plugin. `isKnown`: the program saw at once that it had failed.
    struct Call { let at: Date, from: String, to: String, byQueue: Bool; var worked: Date?, hasFailed = false, isKnown = false }
    enum Act { case answer(String), launchd, switchAt(from: String, to: String), other }
    struct Left { let at: Date, reset: Date?, call: Int }

    let h = QueueHarness()
    var random: SeededGenerator
    var steps: [String] = []
    var broken: String?

    // What the user has agreed to.
    var members: Set<String> = []
    var goesOn = false, isPaused = false
    /// The accounts that can be in use without anyone having switched by hand since the last agreement.
    var holding: Set<String> = []
    /// Grows with every change that was carried out.
    var changes = 0
    /// The user has resumed or set the queue after the last switch.
    var hasResumed = false
    /// When the queue has left an account, and its reset then.
    var left: [String: Left] = [:]

    var calls: [Call] = []
    var act = Act.other
    /// A `cswap switch` that was stopped at its time limit and takes effect all the same.
    var late: (index: Int, at: Date)?
    var byHand = 0
    /// `cswap switch` has ended, and the program has not read the list since.
    var isUnread = false
    /// Where the program is stopped in this step, counted in moments, and what was stored then.
    var stopsAfter: Int?, saved: Saved?

    /// What there is when the program is stopped: the files, and what has really happened until then.
    struct Saved { let files: URL, isLoaded: Bool, active: String, calls: [Call], holding: Set<String>, hasResumed: Bool, runsOn: Bool }

    init(seed: UInt64) {
        random = SeededGenerator(state: seed)
        h.used = [a: 50, b: 40, c: 20]
        for (id, reset) in resetOf where h.keys.contains(id) { h.resets[id] = reset }
        h.onMoment = { [unowned self] in moment($0) }
    }

    func chance(_ percent: Int) -> Bool { Int.random(in: 0..<100, using: &random) < percent }
    func pick<T>(_ values: [T]) -> T { values.randomElement(using: &random)! }
    func fail(_ text: String) { if broken == nil { broken = text } }

    // MARK: - The checks

    func moment(_ moment: QueueHarness.Moment) {
        // The program is stopped, and only a `cswap switch` that it had started runs on.
        if let saved, !(saved.runsOn && moment == .switched) { return }
        switch moment {
        case .listing:
            if chance(2) { handBeforeTheLook() }
            isUnread = false
        case .switching:
            called(h.switches.last!)
            if chance(25) { h.clock += 100 }
            if chance(4) { hand() }
        case .switched:
            if h.active == calls.last!.to, calls.last!.from != calls.last!.to { worked(h.clock) }
            isUnread = true
            if chance(4) { handBeforeTheLook() }
        case .telling: break
        }
        guard let left = stopsAfter else { return }
        stopsAfter = left - 1
        if left == 0 { save(runsOn: moment == .switching) }
    }

    /// Right after a switch, before the program has looked, a switch by hand hides it: for the program it has failed.
    func handBeforeTheLook() {
        let hides = isUnread && h.active == calls.last?.to
        hand()
        guard hides, h.active != calls.last?.to else { return }
        calls[calls.count - 1].worked = nil
        calls[calls.count - 1].isKnown = true
    }

    func called(_ to: String) {
        let from = h.active!, now = h.clock
        var byQueue = true
        switch act {
        case .other: fail("a switch to \(to) in a step that must not switch")
        case .answer(let account): if account != to { fail("the user agreed to \(account), and the switch went to \(to)") }
        case .launchd:
            if !goesOn || isPaused { fail("a switch to \(to) without an answer, which the user did not allow") }
            if !holding.contains(from) { fail("a switch from \(from), which someone took by hand") }
        case .switchAt(let start, let target):
            byQueue = false
            if from != start || to != target { fail("`switch-at` from \(start) to \(target) has switched from \(from) to \(to)") }
        }
        if byQueue, !members.contains(to) { fail("a switch to \(to), which is not in the queue") }
        // What the user names is taken up to 99%, unless the queue would leave it again by itself.
        if let used = h.used[to] ?? nil, used < (goesOn && byQueue ? min(h.queue!.rules.leaveAt, 99) : 99) {} else { fail("a switch to \(to), which is full or would be left again") }
        // One of which nobody knows whether it worked counts from its start.
        if let last = calls.filter({ !$0.isKnown }).map({ call in call.worked.flatMap { isSeen(call) ? $0 : nil } ?? call.at }).max(), now < last + 180 { fail("two switches within \(now.timeIntervalSince(last)) s") }
        if byQueue, calls.compactMap(\.worked).filter({ $0 > now - 3600 }).count >= 3, !hasResumed { fail("a fourth switch within an hour") }
        calls.append(Call(at: now, from: from, to: to, byQueue: byQueue, isKnown: h.readable && h.behaviour.first == .fails))
        if byQueue { holding.formUnion([from, to]) }
    }

    /// The last call has worked, now or some time ago.
    func worked(_ time: Date) {
        let call = calls.last!
        calls[calls.count - 1].worked = time
        hasResumed = false
        if call.byQueue {
            holding = stopsAfter == nil ? [call.to] : [call.from, call.to]
            // One that goes round once drops it, and has it again only when the user adds it.
            if h.queue?.once != true { left[call.from] = Left(at: h.clock, reset: h.resets[call.from] ?? nil, call: calls.count - 1) }
        } else {
            taken(call.to)
        }
    }

    /// `account` is in use without the queue. It may go on only when it cannot know: nobody has looked since it was in use
    /// before, or a switch of the queue to it was started less than ten minutes ago.
    func taken(_ account: String) {
        byHand += 1
        let own = calls.last { $0.byQueue }
        let isUnseen = h.queue?.inUse.stored == account || own.map { $0.to == account && h.clock < $0.at + 600 } == true
        if isUnseen { holding.insert(account) } else { holding.remove(account) }
    }

    /// After ten minutes a switch that nobody has seen counts as one by hand.
    func checkUnseen() {
        guard let call = calls.last, call.byQueue, call.worked != nil, h.active == call.to, h.clock >= call.at + 600,
              !isSeen(call) else { return }
        taken(call.to)
    }

    /// The question about quota that expires comes once for each point, and not for one that had passed when the queue left the account.
    func asked(_ line: String) {
        for (account, left) in left where line.hasPrefix("cswap queue: \(account) has ") && line.contains(", before that of ") {
            guard let reset = left.reset, reset == h.resets[account] ?? nil, isSeen(calls[left.call]) else { continue }
            func passed(_ time: Date) -> Int { [48.0, 24, 12].filter { reset <= time + $0 * 3600 }.count }
            if passed(h.clock) == passed(left.at) { fail("asked to go back to \(account), which it has just left") }
        }
    }

    /// Nothing is stopped and cswap answers, so after this look the queue knows everything.
    func settle() {
        h.readable = true
        wait(301)
        _ = h.subject.show()
        guard let queue = h.queue, queue.state != .ended else { return }
        if queue.inUse.stored != h.active { fail("the queue says that \(queue.inUse.stored) is in use") }
        if queue.state == .running, !members.contains(h.active!) { fail("the queue goes on with \(h.active!), which is not in it") }
        if byHand == 0, queue.stopped?.text.contains("by hand") == true { fail("nobody has switched by hand") }
        if let call = calls.last, call.byQueue, call.worked != nil, byHand == 0, !h.history.contains(where: { matches($0, call) }) { fail("a switch is not in the history") }
    }

    /// The program has seen that it worked.
    func isSeen(_ call: Call) -> Bool { h.history.contains { matches($0, call) && $0.confirmed != nil } }

    func matches(_ record: SwitchRecord, _ call: Call) -> Bool {
        record.from.stored == call.from && record.to.stored == call.to && abs(record.at.timeIntervalSince(call.at)) < 1
    }

    /// Here nothing may hold the lock: the step has ended, or it waits for cswap. One try, so no clock decides: a Mac that
    /// is busy or sleeps changes nothing.
    func checkLock() {
        guard FileManager.default.fileExists(atPath: h.store.folder.path) else { return }
        if h.store.withLock(waiting: 0, { true }) == nil { fail("the lock is still held") }
    }

    func checkHistory() {
        for (index, record) in h.history.enumerated() {
            if !calls.contains(where: { matches(record, $0) && !$0.hasFailed }) { fail("the history has a switch that was never made, or has failed: \(record)") }
            if h.history[..<index].contains(where: record.isSame) { fail("the history has a switch twice") }
        }
    }

    // MARK: - The end of a process

    func save(runsOn: Bool) {
        let copy = FileManager.default.temporaryDirectory.appendingPathComponent("queue-random-\(UUID().uuidString)")
        try! FileManager.default.copyItem(at: h.root, to: copy)
        saved = Saved(files: copy, isLoaded: h.launchctl.loaded, active: h.active!, calls: calls, holding: holding, hasResumed: hasResumed, runsOn: runsOn)
    }

    func restore(_ saved: Saved) {
        try! FileManager.default.removeItem(at: h.root)
        try! FileManager.default.moveItem(at: saved.files, to: h.root)
        h.launchctl.loaded = saved.isLoaded
        if !saved.runsOn { (h.active, calls, holding, hasResumed) = (saved.active, saved.calls, saved.holding, saved.hasResumed) }
        self.saved = nil
    }
}
