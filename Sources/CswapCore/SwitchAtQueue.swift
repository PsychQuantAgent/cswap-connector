import Foundation

/// `switch-at --background`, `--status` and `--cancel`: one switch, stored as a queue of two accounts that goes
/// round once, goes on without an answer and asks nothing.
extension QueueSwitch {
    /// Why nothing more can be registered now, or nil. It is said before anything about the usage.
    public func registered() -> SwitchAtOutcome? {
        func no(_ why: String) -> SwitchAtOutcome { SwitchAtOutcome(exit: .agentFailed, line: why) }
        if old.exists { return no(OldRegistration.refusal) }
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
        if old.exists, let there = registered() { return there }
        return store.withLock(waiting: Self.wait, creating: true) { () -> SwitchAtOutcome in
            if let there = registered() { return there }
            guard case .success(let accounts) = reader.accounts() else {
                return SwitchAtOutcome(exit: .cannotRead, line: "nothing is registered, because cswap cannot be read now")
            }
            let ids = [options.fromID, options.toID], recent = store.recentSwitches(now())
            var queue = Queue(ids, inUse: ids[0], now: now())
            queue.accounts = ids.map { Queue.Entry($0, accounts, now()) }
            queue.once = true
            // The switches before this one count too: they are what gets accounts flagged.
            queue.switches = Set((store.queue?.switches ?? []) + recent).sorted()
            queue.until = options.until
            queue.every = options.interval
            queue.rules.leaveAt = options.at
            queue.rules.goOnWithoutAnswer = true
            queue.rules.exact = true

            // The first look here, so that it is known at once whether the switch was due already.
            queue = advance(queue, before: nil, accounts)
            if queue.state == .ended { return SwitchAtOutcome(exit: .switched, line: "ended at once: \(queue.stopped?.text ?? "")") }
            if let error = store.queue == nil ? "the switch cannot be stored" : agent.register(every: options.interval) {
                return SwitchAtOutcome(exit: .agentFailed, line: store.remove() ? error : "\(error); it is still stored, so end it with `switch-at --cancel`")
            }
            return SwitchAtOutcome(exit: .switched, line: "registered: " + SwitchAt.announcement(options.with(interval: max(options.interval, QueueAgent.shortest)), options.until ?? now()))
        } ?? Self.busy
    }

    public func status(estimate: (_ account: AccountID, _ name: String) -> String? = { _, _ in nil }) -> String {
        if let text = old.status() { return text }
        guard let queue = store.queue, queue.isSingleSwitch else {
            return "nothing is registered" + (store.queue.map { $0.state == .ended ? "" : "; there is a queue, see `queue show`" } ?? "")
        }
        guard queue.state != .ended else { return "nothing is registered; the last one ended with:\n  \(queue.stopped?.text ?? "")" }
        let time = now()
        var lines = ["registered\(agent.isRegistered ? "" : ", but its LaunchAgent is missing; the next session start brings it back"): \(queue.singleText), until \(queue.until.map(SwitchAt.timestamp) ?? "no end time")"]
        lines.append(QueueText.show(queue, time))
        if let account = queue.accounts.first?.id, let estimate = estimate(account, queue.name(account)) { lines.append(estimate) }
        return lines.joined(separator: "\n")
    }

    public func cancel() -> SwitchAtOutcome {
        if let outcome = old.cancel() { return outcome }
        let nothing = SwitchAtOutcome(exit: .switched, line: "nothing is registered")
        guard let queue = store.queue, queue.isSingleSwitch, queue.state != .ended else {
            // What is left when an earlier removal was not confirmed. Only launchd knows it when the file is gone.
            guard store.queue?.needsAgent != true, !agent.remove() else { return nothing }
            return SwitchAtOutcome(exit: .agentFailed, line: QueueAgent.notStopped)
        }
        return store.withLock(waiting: Self.wait) { () -> SwitchAtOutcome in
            guard let queue = store.queue, queue.isSingleSwitch, queue.state != .ended else { return nothing }
            var ended = queue
            ended.stop("cancelled", now())
            if let error = commit(ended, before: queue) { return SwitchAtOutcome(exit: .agentFailed, line: error) }
            guard agent.remove() else { return SwitchAtOutcome(exit: .agentFailed, line: QueueAgent.notStopped) }
            return SwitchAtOutcome(exit: .switched, line: "cancelled: \(queue.singleText)")
        } ?? Self.busy
    }

    /// Once per session start: the LaunchAgent of a queue that goes on is there, and starts the newest program.
    public func refreshAgent() {
        guard store.queue?.needsAgent == true else { return }
        _ = store.withLock(waiting: 0) { if let queue = store.queue, queue.needsAgent { agent.refresh(every: queue.every) } }
    }

    /// The body of `queue-step`. launchd ends this process when its job is removed, so that comes last.
    public func runStep() { if step() { agent.removeSelf() } }
}

extension QueueSwitch {
    /// Not while the LaunchAgent may still name an old one, so after `refreshAgent`.
    public func removeUnusedVersions() { ProgramVersions(agent: agent, old: old).removeUnused() }
}
