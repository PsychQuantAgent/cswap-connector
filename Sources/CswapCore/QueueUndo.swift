import Foundation

/// Taking back the last change of the user: what they had set comes back, and what was read since then stays.
extension Queue {
    /// `last.queue` was the queue before the change. `now` has no queue when the change was `stop`.
    static func undoing(_ last: AccountLimits.Last, now current: Queue?, _ accounts: [Account], recent: [Date], _ now: Date) -> Result<Queue?, QueueRefusal> {
        func no(_ text: String) -> Result<Queue?, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        let running = current.flatMap { $0.state == .ended ? nil : $0 }
        guard let earlier = last.queue else {
            // There was none: the change was the first order, or one of a limit alone.
            return .success(running == nil ? current : nil)
        }
        guard let running else {
            if current?.isSingleSwitch == false { return no("the queue has gone round once and has ended since then; set a new one with `queue set`") }
            var back = earlier
            // Whatever has happened to a switch from then, nothing of it is waited for now.
            back.attempt = nil
            back.question = nil
            back.switches = Set(back.switches + recent).sorted()
            back = back.noting(accounts, now, line: nil).queue
            return back.current == nil ? no(notInQueue(back)) : .success(back)
        }

        var next = running
        // An account that a queue that goes round once has left since then does not come back.
        let left = Set(last.after).subtracting(running.accounts.map(\.id))
        let restored = earlier.accounts.filter { !left.contains($0.id) }.map { old in
            running.index(of: old.id).map { running.accounts[$0] } ?? Entry(old.id, accounts, now)
        }
        let over = Set(earlier.accounts.filter { $0.hasReset(now) }.map(\.id))
        next.accounts = restored.filter { !over.contains($0.id) } + byReset(restored.filter { over.contains($0.id) })
        next.rules = earlier.rules
        next.once = earlier.once
        next.newOrder = nil
        guard next.current != nil else { return no(notInQueue(next)) }
        if let to = next.question?.to, next.index(of: to) == nil { next.question = nil }
        if last.isState {
            guard earlier.state != .running || accounts.active != nil else { return no("cswap reports no active account, so the queue cannot go on") }
            next.state = earlier.state
            next.stopped = earlier.stopped.map { var known = $0; known.told = true; return known }
            next.question = nil
        }
        return .success(next)
    }

    private static func notInQueue(_ queue: Queue) -> String {
        "\(queue.name(queue.inUse)) is in use and was not in the queue before the last change; switch to one of its accounts first, or change the queue another way"
    }
}
