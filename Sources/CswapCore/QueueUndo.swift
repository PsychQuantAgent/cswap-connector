import Foundation

/// Taking back the last change of the user: what they had set comes back, and what was read since then stays.
extension Queue {
    /// What `undo` is about. A `switch-at` has its own commands, and nobody can take back that a queue has ended.
    static func undoable(_ queue: Queue?) -> Queue? { queue.flatMap { $0.state == .ended || $0.isSingleSwitch ? nil : $0 } }

    /// `last.queue` was the queue before the change. `current` is nil when the change was `stop`. `areBack`: the limits from
    /// before the change are those of now.
    static func undoing(_ last: AccountLimits.Last, now current: Queue?, areBack: Bool, _ accounts: [Account],
                        recent: [Date], lastSwitch: SwitchRecord?, _ now: Date) -> Result<Queue?, QueueRefusal> {
        func no(_ text: String) -> Result<Queue?, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        let running = undoable(current)
        // The program was stopped after it had stored the limits, and before the queue. Then only the limits have changed.
        if let running, let edition = running.edition, edition == last.queue?.edition { return .success(running) }
        // The second one is the same for a queue that has no edition yet.
        guard running?.edition == last.edition || running != nil && running?.edition == last.queue?.edition else {
            guard running == nil else { return no("the queue has changed since the last change that can be taken back, for example by a session with an older version of the plugin") }
            // The limits have outlived the queue.
            return areBack ? no("the queue has ended since then; set a new one with `queue set`") : .success(current)
        }
        // There was none: the change was the first order, or one of a limit alone.
        guard let earlier = last.queue else { return .success(running == nil ? current : nil) }
        guard let running else { return broughtBack(earlier, accounts, recent: recent, lastSwitch: lastSwitch, now) }

        var next = running
        // An account that a queue that goes round once has left since then does not come back.
        let left = last.after.filter { running.index(of: $0) == nil }
        let restored = earlier.accounts.filter { old in !left.contains { $0.isSame(as: old.id) } }
        // Those whose week has reset since then were put at the end.
        let rotated = running.rotated(since: last.after)
        let atEnd = restored.filter { old in old.hasReset(now) || rotated.contains { $0.isSame(as: old.id) } }.map(\.id)
        func asNow(_ old: Entry) -> Entry { running.index(of: old.id).map { running.accounts[$0] } ?? Entry(old.id, accounts, now) }
        next.accounts = restored.filter { !atEnd.contains($0.id) }.map(asNow) + byReset(restored.filter { atEnd.contains($0.id) }.map(asNow))
        guard next.accounts.count > 1 else { return no("only one account would be left in the queue; `queue stop` ends it") }
        next.rules = earlier.rules
        next.once = earlier.once
        if next.accounts.map(\.id) != running.accounts.map(\.id) { next.newOrder = nil }
        guard next.current != nil else { return no(notInQueue(next)) }
        if let to = next.question?.to, next.index(of: to) == nil { next.question = nil }
        if last.isState {
            if earlier.state == .running, let why = next.cannotGoOn(accounts) { return no(why) }
            next.state = earlier.state
            next.stopped = earlier.stopped.map { var known = $0; known.told = true; return known }
            next.question = nil
        }
        return .success(next)
    }

    /// After `stop`.
    private static func broughtBack(_ earlier: Queue, _ accounts: [Account], recent: [Date], lastSwitch: SwitchRecord?, _ now: Date) -> Result<Queue?, QueueRefusal> {
        var back = earlier
        // Whatever has happened to a switch from then, nothing of it is waited for now.
        back.attempt = nil
        back.question = nil
        back.switches = Set(back.switches + recent).sorted()
        back = back.noting(accounts, now, line: nil, last: lastSwitch).queue
        if back.current == nil { return .failure(QueueRefusal(text: notInQueue(back))) }
        if back.state == .ended { return .failure(QueueRefusal(text: "someone has switched to \(back.name(back.inUse)) since then, and a queue that goes round once ends with that; set a new one with `queue set`")) }
        return .success(back)
    }

    /// The accounts that the queue itself has moved to its end since it had the order `ids`.
    private func rotated(since ids: [AccountID]) -> [AccountID] {
        var rest = ids[...]
        return accounts.map(\.id).drop { id in
            guard let index = rest.firstIndex(where: { $0.isSame(as: id) }) else { return false }
            rest = rest[(index + 1)...]
            return true
        }.map { $0 }
    }

    private static func notInQueue(_ queue: Queue) -> String {
        "\(queue.name(queue.inUse)) is in use and was not in the queue before the last change; switch to one of its accounts first, or change the queue another way"
    }

    /// Why a paused queue cannot run again, or nil.
    func cannotGoOn(_ accounts: [Account]) -> String? {
        if isUnclear == true { return "the queue does not know which accounts are meant, so set the order again with their numbers: `queue set <number> <number> …`" }
        if accounts.active == nil { return "cswap reports no active account, so the queue cannot go on" }
        let name = name(inUse)
        return current != nil ? nil : "\(name) is in use and is not in the queue; add it with `queue add \(shellWord(name))`, or switch with cswap to an account of the queue"
    }
}
