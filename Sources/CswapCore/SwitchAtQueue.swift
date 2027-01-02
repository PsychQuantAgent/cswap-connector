import Foundation

/// `switch-at --background`, `--status` and `--cancel`: one switch, stored as a queue of two accounts that goes
/// round once, and has its own percentage.
extension QueueSwitch {
    /// Why nothing more can be registered now, or nil. It is said before anything about the usage.
    public func registered() -> SwitchAtOutcome? {
        func no(_ why: String) -> SwitchAtOutcome { SwitchAtOutcome(exit: .agentFailed, line: why) }
        if let why = old.refusal() { return no(why) }
        switch store.read() {
        case .unreadable(let why): return no(Self.unreadable(why).line)
        case .queue(let queue) where queue.state != .ended:
            return no(queue.isSingleSwitch ? "one is already registered: \(queue.singleText); remove it with `switch-at --cancel`"
                : "there is a queue already: \(queue.accounts.map { queue.name($0.id) }.joined(separator: ", ")); end it with `queue stop` first")
        case .queue, .none: return nil
        }
    }

    /// The accounts and the end time of the options are set. Nothing else of the read that set them counts here.
    public func register(_ options: SwitchAtOptions) -> SwitchAtOutcome {
        // Before the folder of the queue is made.
        if let there = registered() { return there }
        return store.withLock(waiting: Self.wait, creating: true) { () -> SwitchAtOutcome in
            if let there = registered() { return there }
            guard case .success(let accounts) = reader.accounts() else {
                return SwitchAtOutcome(exit: .cannotRead, line: "nothing is registered, because cswap cannot be read now")
            }
            let ids = [options.fromID, options.toID], recent = store.recentSwitches(now())
            var queue = Queue(ids, inUse: ids[0], now: now())
            queue.accounts = ids.map { Queue.Entry($0, accounts, now()) }
            queue.once = true
            queue.edition = UUID()
            // The switches before this one count too: they are what gets accounts flagged.
            queue.switches = Set((store.queue?.switches ?? []) + recent).sorted()
            queue.until = options.until
            queue.every = options.interval
            queue.rules.leaveAt = options.at
            queue.rules.exact = true
            queue.limits = (try? store.readLimits().get().accounts) ?? []

            // The first look here, so that it is known at once whether the switch was due already.
            queue = advance(queue, before: nil, accounts, reader: reader)
            // Only a switch that was made leaves one account. Otherwise nothing has changed, and `undo` is for the change before.
            if queue.state == .ended { return SwitchAtOutcome(exit: .switched, line: "ended at once: \(queue.stopped?.text ?? "")" + (queue.accounts.count == 1 ? forgetLastChange() : "")) }
            // The file of an ended queue can still be there.
            guard store.queue?.edition == queue.edition else { return SwitchAtOutcome(exit: .agentFailed, line: "nothing is registered, because the switch cannot be stored") }
            if let error = agent.register(every: options.interval ?? QueueAgent.interval) {
                let tried = queue.attempt.map { attempt in
                    let name = queue.name(attempt.to)
                    return attempt.failed.map { "the switch to \(name) failed: \($0)" } ?? QueueText.tried(attempt, name)
                }
                let left = store.remove() ? nil : "it is still stored, so end it with `switch-at --cancel`"
                return SwitchAtOutcome(exit: .agentFailed, line: [error, tried, left].compactMap(\.self).joined(separator: "; "))
            }
            return SwitchAtOutcome(exit: .switched, line: "registered: " + SwitchAt.announcement(options.with(interval: options.interval.map { max($0, QueueAgent.shortest) }), options.until ?? now()) + forgetLastChange())
        } ?? Self.busy
    }

    /// The last change is this switch now, and `undo` is not for it. Returns what has to be said when that cannot be stored.
    private func forgetLastChange() -> String {
        guard var limits = try? store.readLimits().get(), limits.last != nil else { return "" }
        limits.last = nil
        return store.save(limits).map { ". But `queue undo` can still bring back what was there before, because \(store.limitsFile.path) cannot be written: \($0)" } ?? ""
    }

    public func status(estimate: (_ account: AccountID, _ name: String) -> String? = { _, _ in nil }) -> String {
        let older = old.status()
        let stored: Queue?
        switch store.readQueue() {
        case .failure(let error): return ([older] + [Self.unreadable(error.why).line]).compactMap(\.self).joined(separator: "\n")
        case .success(let queue): stored = queue
        }
        guard let queue = stored, queue.isSingleSwitch, queue.state != .ended || older == nil else {
            return older ?? "nothing is registered" + (stored.map { $0.state == .ended ? "" : "; there is a queue, see `queue show`" } ?? "")
        }
        guard queue.state != .ended else { return "nothing is registered; the last one ended with:\n  \(queue.stopped?.text ?? "")" }
        let time = now()
        var lines = ["registered\(agent.isRegistered ? "" : ", but its LaunchAgent is missing; the next session start brings it back"): \(queue.singleText), until \(queue.until.map(SwitchAt.timestamp) ?? "no end time")"]
        lines.append(QueueText.show(queue, time))
        if case .failure(let error) = store.readLimits() { lines.append("Nothing is switched now, because \(error.why).") }
        if let account = queue.accounts.first?.id, let estimate = estimate(account, queue.name(account)) { lines.append(estimate) }
        return (lines + [older].compactMap(\.self)).joined(separator: "\n")
    }

    /// Ends the switch of this version and what an older one registered. It says so only when launchd has confirmed both.
    public func cancel() -> SwitchAtOutcome {
        let ended = [cancelOwn(), old.cancel()].compactMap(\.self)
        guard let worst = ended.first(where: { $0.exit != .switched }) ?? ended.first else { return SwitchAtOutcome(exit: .switched, line: "nothing is registered") }
        return SwitchAtOutcome(exit: worst.exit, line: ended.map(\.line).joined(separator: "\n"))
    }

    /// nil when there is nothing.
    private func cancelOwn() -> SwitchAtOutcome? {
        // Its end does not depend on the limits, so it works when these cannot be read.
        func waiting() -> Queue? { (try? store.readQueue().get()).flatMap { $0 }.flatMap { $0.isSingleSwitch && $0.state != .ended ? $0 : nil } }
        if case .failure(let error) = store.readQueue() { return Self.unreadable(error.why) }
        guard waiting() != nil else {
            // What is left when an earlier removal was not confirmed. Only launchd knows it when the file is gone.
            guard (try? store.readQueue().get())??.needsAgent != true, !agent.remove() else { return nil }
            return SwitchAtOutcome(exit: .agentFailed, line: QueueAgent.notStopped)
        }
        return store.withLock(waiting: Self.wait) { () -> SwitchAtOutcome? in
            guard let queue = waiting() else { return nil }
            var ended = queue
            ended.stop("cancelled", now())
            if let error = commit(ended, before: queue) { return SwitchAtOutcome(exit: .agentFailed, line: error) }
            guard agent.remove() else { return SwitchAtOutcome(exit: .agentFailed, line: QueueAgent.notStopped) }
            return SwitchAtOutcome(exit: .switched, line: "cancelled: \(queue.singleText)")
        } ?? Self.busy
    }

    /// Once per session start: the LaunchAgent of a running queue is there, and starts the newest program.
    public func refreshAgent() {
        guard let queue = store.queue, usesJob(queue) else { return }
        _ = store.withLock(waiting: 0) { if let queue = store.queue, usesJob(queue) { agent.refresh(every: queue.every) } }
    }

    /// A paused queue needs no job. One that is there moves to the newest program all the same.
    func usesJob(_ queue: Queue) -> Bool { queue.needsAgent && (queue.state == .running || agent.isRegistered) }

    /// The body of `queue-step`. launchd ends this process when its job is removed, so that comes last.
    public func runStep() { if step() { agent.removeSelf() } }
}

extension QueueSwitch {
    /// Not while the LaunchAgent may still name an old one, so after `refreshAgent`.
    public func removeUnusedVersions() { ProgramVersions(agent: agent, old: old).removeUnused() }
}
