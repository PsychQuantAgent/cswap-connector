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
    /// One call of `cswap switch` by the plugin. `worked` is what has really happened, and the rest what the program can know.
    struct Call {
        let at: Date, from: String, to: String, byQueue: Bool, behaviour: QueueHarness.Behaviour
        var worked: Date?
        /// cswap has said that it worked, and the program was not stopped before it could write that down.
        var isReported = false
        /// The list right after it had another account in use, and cswap had ended.
        var isKnown = false
        /// After it, the queue has seen another account in use.
        var isOver = false
        /// The program said that it failed.
        var hasFailed = false
    }
    enum Act { case answer(String), launchd, switchAt(from: String, to: String), other }
    struct Left { let at: Date, reset: Date?, call: Int }

    let h = QueueHarness()
    var random: SeededGenerator
    var steps: [String] = []
    var broken: String?

    /// The limits of one account, as the user has set them.
    struct Limits { var always: AccountLimit?, week: AccountLimit?, isSkipped = false, until: Date? }
    /// Everything that `undo` brings back.
    struct Agreed { let members: Set<String>, goesOn: Bool, isPaused: Bool, limits: [String: Limits], hadQueue: Bool }

    // What the user has agreed to.
    var limits: [String: Limits] = [:]
    /// `after`: there was a queue after the change.
    var prior: (agreed: Agreed, isState: Bool, after: Bool)?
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
    /// cswap answers again after some time.
    var isSlow = false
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
    func fail(_ text: String) {
        guard broken == nil else { return }
        let last = calls.suffix(2).map { "  \(Int($0.at.timeIntervalSince(start))) s: \($0.from) -> \($0.to), \($0)" }
        broken = ([text, "  queue: \(h.queue?.inUse.stored ?? "none"), \(h.queue?.stopped?.text ?? "running"), really \(h.active!), may go on with \(holding.sorted())"] + last
            + h.history.suffix(2).map { "  history: \(Int($0.at.timeIntervalSince(start))) s \($0.to.stored), \($0.why), \($0.confirmed.map { String(Int($0.timeIntervalSince(start))) } ?? "unknown")" }).joined(separator: "\n")
    }

    // MARK: - The checks

    func moment(_ moment: QueueHarness.Moment) {
        // The program is stopped, and only a `cswap switch` that it had started runs on.
        if let saved, !(saved.runsOn && moment == .switched) { return }
        let isFirstLook = moment == .listing && isUnread
        switch moment {
        case .listing:
            if chance(2) { hand() }
            if isFirstLook, calls.last!.behaviour == .works { calls[calls.count - 1].isReported = true }
            isUnread = false
        case .switching:
            called(h.switches.last!)
            if chance(25) { h.clock += 100 }
            if chance(5) { sleep() }
            if chance(4) { hand() }
        case .switched:
            if h.active == calls.last!.to, calls.last!.from != calls.last!.to { worked(h.clock) }
            isUnread = true
            if chance(4) { hand() }
            if chance(5) { sleep() }
            if chance(15) { h.readable = false; isSlow = true }
        case .telling: break
        }
        if let left = stopsAfter {
            stopsAfter = left - 1
            if left == 0 { save(runsOn: moment == .switching) }
        }
        if isFirstLook, h.readable { sawResult() }
    }

    /// The list right after the switch. A switch by hand before it hides the one of the program: for that it has failed.
    func sawResult() {
        let call = calls.last!
        guard h.active != call.to, [.works, .fails].contains(call.behaviour) else { return }
        calls[calls.count - 1].worked = nil
        calls[calls.count - 1].isReported = false
        calls[calls.count - 1].isKnown = true
        if call.byQueue, canBeOwn(h.active!) { holding.insert(h.active!) }
    }

    func sleep() {
        h.clock += pick([700, 3600, 8 * 3600])
        nextWeeks()
        note("the Mac has slept")
    }

    func called(_ to: String) {
        let from = h.active!, now = h.clock
        var byQueue = true
        switch act {
        case .other: fail("a switch to \(to) in a step that must not switch")
        case .answer(let account): if account != to { fail("the user agreed to \(account), and the switch went to \(to)") }
        case .launchd:
            if !goesOn || isPaused { fail("a switch to \(to) by itself, which the user did not allow") }
            if !holding.contains(from) { fail("a switch from \(from), which someone took by hand") }
            if let cap = cap(from), let used = h.used[from] ?? nil, used < min(cap, 99) { fail("left \(from) at \(used)%, below its limit of \(cap)%") }
            if thisWeek(to)?.isSkipped == true { fail("a switch to \(to), which the user has skipped") }
        case .switchAt(let start, let target):
            byQueue = false
            if from != start || to != target { fail("`switch-at` from \(start) to \(target) has switched from \(from) to \(to)") }
        }
        if byQueue, !members.contains(to) { fail("a switch to \(to), which is not in the queue") }
        // What the user names is taken up to 99%, unless the queue would leave it again by itself.
        if let used = h.used[to] ?? nil, used < (goesOn && byQueue ? min(cap(to) ?? h.queue!.rules.leaveAt, 99) : 99) {} else { fail("a switch to \(to), which is full or would be left again") }
        // One of which nobody knows whether it worked counts from its start.
        func time(_ call: Call) -> Date { isCertain(call) ? call.worked ?? call.at : call.at }
        if let last = calls.filter({ !$0.isKnown }).map(time).max(), now < last + 180 { fail("two switches within \(now.timeIntervalSince(last)) s") }
        if byQueue, calls.filter({ $0.worked != nil && time($0) > now - 3600 }).count >= 3, !hasResumed { fail("a fourth switch within an hour") }
        calls.append(Call(at: now, from: from, to: to, byQueue: byQueue, behaviour: h.behaviour.first ?? .works))
        if byQueue { holding.formUnion([from, to]) }
    }

    /// The limits that hold now. Without a known reset the queue goes on with the one that it expects, so nothing is said then.
    func thisWeek(_ account: String) -> Limits? {
        guard let reset = h.resets[account] ?? nil, var own = limits[account] else { return nil }
        if let until = own.until, until <= h.clock || reset > until + 3600 { (own.week, own.isSkipped) = (nil, false) }
        return own
    }

    func cap(_ account: String) -> Double? {
        guard let own = thisWeek(account), let limit = own.week ?? own.always, let reset = h.resets[account] ?? nil else { return nil }
        let hours = reset.timeIntervalSince(h.clock) / 3600
        return hours <= 0 || hours > 24 ? limit.usual : hours > 1 ? limit.lastDay : limit.lastHour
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

    /// `account` is in use without the queue. It may go on only when it cannot know that.
    func taken(_ account: String) {
        byHand += 1
        if canBeOwn(account) { holding.insert(account) } else { holding.remove(account) }
    }

    /// As long as the queue has seen no other account after its last switch, the target can be in use because of that:
    /// at any age when it is known that the switch worked, and for ten minutes when nobody knows the result.
    /// Without such a switch, nobody has looked since the account was in use before.
    func canBeOwn(_ account: String) -> Bool {
        if let own = calls.last(where: \.byQueue), !own.isOver, !own.isKnown {
            if isCertain(own) { return own.to == account }
            if own.to == account, h.clock < own.at + 600 { return true }
        }
        return h.queue?.inUse.stored == account
    }

    /// After ten minutes nobody can say whether a switch without a known result was the reason. That is no switch by hand.
    func checkUnseen() {
        guard let call = calls.last, call.byQueue, call.worked != nil, h.active == call.to, !canBeOwn(call.to) else { return }
        holding.remove(call.to)
    }

    /// The queue has read which account is in use. A switch without a known result can still take effect while that is the one from before.
    func looked() {
        guard let last = calls.lastIndex(where: \.byQueue), h.active != calls[last].to else { return }
        if isCertain(calls[last]) || h.active != calls[last].from { calls[last].isOver = true }
    }

    /// A reminder comes only for an account that has one. The one about quota that expires comes once for each point, and not
    /// for one that had passed when the queue left the account.
    func told(_ line: String) {
        let limits = h.queue?.limits ?? []
        for account in h.keys {
            let reminder = limits.of(AccountID(stored: account))?.reminder, name = h.queue?.name(AccountID(stored: account)) ?? account
            if line.contains("\(name) has used "), !line.contains("No other account"), reminder?.at.isEmpty != false { fail("told the usage of \(account), which has no reminder") }
            if line.contains("\(name) has "), line.contains(", before that of "), !line.contains("has used"), reminder?.beforeReset != true { fail("told that the quota of \(account) expires, without a reminder") }
        }
        for (account, left) in left where line.hasPrefix("cswap queue: \(account) has ") && line.contains(", before that of ") {
            guard let reset = left.reset, reset == h.resets[account] ?? nil, isCertain(calls[left.call]) else { continue }
            func passed(_ time: Date) -> Int { [48.0, 24, 12].filter { reset <= time + $0 * 3600 }.count }
            if passed(h.clock) == passed(left.at) { fail("told to go back to \(account), which it has just left") }
        }
    }

    /// Nothing is stopped and cswap answers, so after this look the queue knows everything.
    func settle() {
        h.readable = true
        wait(301)
        _ = h.subject.show()
        looked()
        for call in calls where call.isReported && !isSeen(call) { fail("cswap reported the switch to \(call.to), and the history does not say that it worked") }
        guard let queue = h.queue, queue.state != .ended else { return }
        if queue.inUse.stored != h.active { fail("the queue says that \(queue.inUse.stored) is in use") }
        if queue.state == .running, !members.contains(h.active!) { fail("the queue goes on with \(h.active!), which is not in it") }
        if byHand == 0, let stopped = queue.stopped {
            if stopped.text.contains("by hand") { fail("nobody has switched by hand") }
            if stopped.text.contains("nobody has seen"), let own = calls.last(where: \.byQueue), own.isReported || stopped.at < own.at + 600 { fail("the queue did not know its own switch") }
        }
        if let call = calls.last, call.byQueue, call.worked != nil, byHand == 0, !h.history.contains(where: { matches($0, call) }) { fail("a switch is not in the history") }
    }

    /// The program knows that it worked, from cswap or from the list.
    func isCertain(_ call: Call) -> Bool { call.isReported || isSeen(call) }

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
        // Whoever reads the list next is another process, which has not heard what cswap said.
        isUnread = false
        self.saved = nil
    }
}
