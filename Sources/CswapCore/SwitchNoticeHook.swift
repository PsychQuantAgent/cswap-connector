import Foundation

/// What the hooks do with a notice. None of them runs cswap or uses the network.
public struct SwitchNoticeHook: Sendable {
    let notices: NoticeStore
    /// nil in a session that cannot be woken.
    let stopped: StoppedSession.Store?
    let pending: PendingStore

    init(notices: NoticeStore, stopped: StoppedSession.Store?, pending: PendingStore) {
        (self.notices, self.stopped, self.pending) = (notices, stopped, pending)
    }

    public init(root: URL, environment: [String: String]) {
        self.init(notices: NoticeStore(root: root), stopped: StoppedSession.Store(root: root, environment: environment), pending: PendingStore(root: root))
    }

    /// PostToolBatch, in the main conversation and in every agent. Each is told once, because each has a context of its own.
    public func afterTools(_ input: HookInput, now: Date = Date()) -> String {
        guard let session = input.sessionID, let notice = notices.take(NoticeReader(session: session, agent: input.agentID), now: now),
              !startedLater(input, than: notice) else { return "" }
        return jsonString(["hookSpecificOutput": ["hookEventName": "PostToolBatch", "additionalContext": text(notice, input)]])
    }

    /// UserPromptSubmit. The message of the waiting process arrives here too.
    public func beforePrompt(_ input: HookInput, now: Date = Date()) -> String {
        guard let session = input.sessionID else { return "" }
        let arrived = PromptOrigin(input.prompt) == .switchMessage
        let wait = goesOn(arrived)
        // The message can name an earlier switch than the current notice. It has arrived all the same.
        let failed = arrived ? nil : wait?.sent.map { "The cswap-connector plugin could not wake this session with a message at \(SwitchAt.timestamp($0)), after the account in use had changed." }
        return [notice(input, session, now), failed].compactMap { $0 }.joined(separator: " ")
    }

    private func notice(_ input: HookInput, _ session: String, _ now: Date) -> String? {
        guard let current = notices.current() else { return nil }
        // It proposes to leave the account that was left already.
        pending.discard(session, before: current.at + SwitchNotice.oldLogin)
        guard let notice = notices.take(NoticeReader(session: session), now: now), !notice.isTold(by: input.prompt) else { return nil }
        return text(notice, input)
    }

    /// The session goes on, so nothing has to wake it any more. Returns the wait that this ends.
    private func goesOn(_ arrived: Bool) -> StoppedSession? {
        guard let stopped, stopped.load() != nil else { return nil }
        return stopped.changing {
            guard var wait = stopped.load(), wait.arrived != true else { return nil }
            if arrived, wait.sent != nil {
                wait.arrived = true
                stopped.save(wait)
            } else {
                stopped.remove()
            }
            return wait
        }
    }

    /// UserPromptSubmit. A prompt of the user ends Claude Code's own wait for the reset, but a message in the inbox does not.
    /// So Claude Code would start the task again that the message has started. Returns the answer that blocks this, or nil.
    public func secondStart(_ input: HookInput, now: Date = Date()) -> String? {
        guard PromptOrigin(input.prompt) == .continuation, let wait = stopped?.load(), wait.arrived == true, let sent = wait.sent,
              // Before the reset, the user wrote or pasted it.
              let reset = (wait.limits.weekly + wait.limits.session).max(), now >= reset - LimitErrors.tolerance else { return nil }
        stopped?.remove()
        return jsonString([
            "decision": "block",
            "reason": "cswap-connector: the limit has reset, but this session was told at \(SwitchAt.timestamp(sent)) to go on with another account, so the task is not started a second time. Nothing needs to be done.",
            "hookSpecificOutput": ["hookEventName": "UserPromptSubmit", "suppressOriginalPrompt": true] as [String: Any],
        ])
    }

    /// SessionStart, also after `/clear`: the process has another conversation, or its user is back.
    public func sessionStarted() {
        if let stopped, stopped.load() != nil { stopped.changing { stopped.remove() } }
    }

    /// SessionStart, after these accounts were read, which the session sees.
    public func showedAccounts(_ accounts: [Account], session: String?, now: Date = Date()) {
        guard let session, let active = accounts.active?.id, notices.current()?.led(to: active) == true else { return }
        _ = notices.take(NoticeReader(session: session), now: now)
    }

    /// StopFailure. `start` starts the waiting process with this id.
    /// An agent has no inbox: the session that started it is told that the agent failed, and goes on with it.
    public func stopped(_ input: HookInput, now: Date = Date(), start: (String) -> Void) {
        guard input.error == "rate_limit", input.agentID == nil, let stopped else { return }
        // Claude Code waits for another reset now, whichever limit it was.
        let limits = [input.lastAssistantMessage, input.errorDetails].compactMap { $0.flatMap { LimitErrors(text: $0, logged: now) } }.first
        let session = limits.map { StoppedSession(id: UUID().uuidString, at: now, limits: $0) }
        let isStored = stopped.changing {
            stopped.remove()
            return session.map { stopped.save($0) } ?? false
        }
        if isStored, let session { start(session.id) }
    }

    /// The secret of the session's inbox. The program removes it from its environment, so that nothing it starts gets it.
    public static let tokenVariable = SessionInbox.tokenVariable

    /// Starts `wait-for-switch`, which goes on when the hook has ended. It gets the token as input.
    public static func startWaiting(binary: String, environment: [String: String]) -> (String) -> Void {
        { id in _ = DetachedProcess.start(binary, ["wait-for-switch", id], input: environment[tokenVariable] ?? "") }
    }

    /// The body of `wait-for-switch`. `input` is what `startWaiting` gave it.
    public static func wait(root: URL, id: String, input: Data, environment: [String: String]) {
        WakeUp.run(root: root, id: id, environment: environment.merging([tokenVariable: String(decoding: input, as: UTF8.self)]) { $1 })
    }

    // MARK: - Agents

    private func text(_ notice: SwitchNotice, _ input: HookInput) -> String {
        notice.text(agents: input.agentID == nil && agents(input).map { FileManager.default.fileExists(atPath: $0.path) } ?? false)
    }

    /// Whether the reader is an agent that was started when the new account was in use already.
    private func startedLater(_ input: HookInput, than notice: SwitchNotice) -> Bool {
        guard let agent = input.agentID, let log = agents(input)?.appendingPathComponent("agent-\(PendingStore.safe(agent)).jsonl") else { return false }
        let created = (try? FileManager.default.attributesOfItem(atPath: log.path))?[.creationDate] as? Date
        return created.map { $0 > notice.at } ?? false
    }

    /// Where Claude Code keeps the logs of the agents of a session. Only its presence and the dates in it are looked at.
    private func agents(_ input: HookInput) -> URL? {
        input.transcriptPath.map { URL(fileURLWithPath: $0).deletingPathExtension().appendingPathComponent("subagents") }
    }
}
