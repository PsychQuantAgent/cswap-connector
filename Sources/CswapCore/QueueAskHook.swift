import Foundation

/// The `Stop` hook: at a break, one line for the user when the queue has a question or something to tell.
///
/// It never switches and starts nothing that does. The wrapper calls it only when `next-look` has passed.
public struct QueueAskHook: Sendable {
    let queue: QueueSwitch
    let hints: QueueHints
    let sessions: WorkingSessions
    /// Nobody reads the answers of `claude -p` and the SDK, so they must not use up a question. Claude Code sets this
    /// variable, but does not document it; without it the question is shown.
    let isScript: Bool

    init(queue: QueueSwitch, hints: QueueHints, sessions: WorkingSessions, isScript: Bool = false) {
        self.queue = queue
        self.hints = hints
        self.sessions = sessions
        self.isScript = isScript
    }

    public init(dataRoot: URL, environment: [String: String], reader: Reader) {
        self.init(
            queue: QueueSwitch(dataRoot: dataRoot, environment: environment, reader: reader), hints: QueueHints(dataRoot: dataRoot, environment: environment),
            sessions: WorkingSessions(), isScript: environment["CLAUDE_CODE_ENTRYPOINT"]?.hasPrefix("sdk") == true)
    }

    private enum Line { case question(Queue.Question, goesOnAt: String?), said(String), notice(QueueHints.Topic, at: Date, String), unreadable(String) }

    /// Returns the output of the hook, or "".
    public func handle(_ input: HookInput) -> String {
        guard input.isBreak, !isScript, let session = input.sessionID else { return "" }
        // Another session that ends its answer at this moment has the lock and asks.
        guard let line = queue.store.withLock(waiting: 0, { claim() }).flatMap({ $0 }) else { return "" }
        let text: String
        switch line {
        case .question(let question, let rule):
            hints.showed(.question, question.at, in: session)
            text = QueueText.line(question.text, working: sessions.count(without: session), asking: true, goesOnAt: rule)
        case .said(let what):
            text = QueueText.line(what, working: nil, asking: false)
        case .notice(let topic, let at, let notice):
            hints.showed(topic, at, in: session)
            text = QueueText.line(notice, working: nil, asking: false)
        case .unreadable(let why):
            text = QueueText.line("the queue is paused, because \(why). Nothing is switched.", working: nil, asking: false)
        }
        return jsonString(["systemMessage": text])
    }

    /// Takes what is to be shown, so that no other session shows it too. It is stored before it is printed:
    /// a question that is lost is better than one that comes again and again.
    private func claim() -> Line? {
        let store = queue.store, time = queue.now()
        guard store.isDue(time) else { return nil }
        let stored: Queue
        switch store.read() {
        case .none: store.setNextLook(nil); return nil
        case .unreadable(let why): return store.claimNextLook() ? .unreadable(why) : nil
        case .queue(let queue): stored = queue
        }
        var next = stored, hasFailed = false
        // What is waiting to be told needs no reading, and neither does a question right after someone else has read.
        // But after a switch with an open result it is not known which account is in use.
        if next.untold == nil, !stored.isFresh(time) || stored.isLookDue(time) || store.isOpen(stored, time) {
            if case .success(let accounts) = queue.reader.accounts() {
                next = queue.look(stored, accounts, time).queue
            } else {
                hasFailed = true
                store.setNextLook(time + Queue.lookEvery)
                // What is stored can still be a reason to ask.
                var copy = stored
                guard stored.isFresh(time), !store.isOpen(stored, time), copy.ask(time) != nil else { return nil }
            }
        }
        let line: Line?
        if let untold = next.untold {
            line = untold == next.stopped ? .notice(.pause, at: untold.at, QueueText.paused(untold.text, next)) : .notice(.order, at: untold.at, QueueText.whichOrder(untold.text, next))
            next.markTold()
        } else {
            let rule = next.rules.goOnWithoutAnswer ? next.leavesAt(time) : nil
            line = next.ask(time).map { .question($0, goesOnAt: rule) } ?? (next.tellStuck(time) ?? next.remindOfLogins(time)).map { .said($0) }
        }
        let error = queue.commit(next, before: stored)
        // The stored usage can ask for an earlier one.
        if hasFailed { store.setNextLook(time + Queue.lookEvery) }
        return error == nil ? line : nil
    }
}

/// What Claude is told about the queue. Nothing here runs cswap, except after a rate limit.
public struct QueueHints: Sendable {
    static let folder = "queue-shown"
    /// What a session showed. A pause and a new order can be of the same moment.
    enum Topic: String { case question, pause, order }

    let store: QueueStore
    let dataRoot: URL
    /// The plugin's own folder, to name a command that works as it is.
    let pluginRoot: String?
    let now: @Sendable () -> Date

    init(store: QueueStore, dataRoot: URL, pluginRoot: String? = nil, now: @escaping @Sendable () -> Date = { Date() }) {
        self.now = now
        self.store = store
        self.dataRoot = dataRoot
        self.pluginRoot = pluginRoot
    }

    public init(dataRoot: URL, environment: [String: String]) {
        self.init(store: QueueStore(environment: environment), dataRoot: dataRoot, pluginRoot: environment["CLAUDE_PLUGIN_ROOT"].flatMap { $0.isEmpty ? nil : $0 })
    }

    private func file(_ session: String) -> URL { dataRoot.appendingPathComponent(Self.folder).appendingPathComponent(PendingStore.safe(session)) }

    /// Notes that this session has now shown the question or notice from `date`.
    func showed(_ topic: Topic, _ date: Date, in session: String) {
        let url = file(session)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? Data("\(topic.rawValue) \(SwitchAt.timestamp(date)) \(SwitchAt.timestamp(now()))".utf8).write(to: url, options: .atomic)
    }

    func command(_ arguments: String) -> String {
        guard let pluginRoot else { return "`\(arguments)` (the cswap-switch skill says how to run it)" }
        func quoted(_ path: String) -> String { "'" + path.replacingOccurrences(of: "'", with: "'\\''") + "'" }
        return "`CLAUDE_PLUGIN_DATA=\(quoted(dataRoot.path)) \(quoted(pluginRoot + "/bin/cswap-connector-wrapper.sh")) \(arguments)`"
    }

    /// UserPromptSubmit: once, in the session that showed it, if it is still open. It waits for a prompt that can be the user's.
    func forPrompt(_ session: String?, prompt: String? = nil) -> String? {
        guard let session, PromptOrigin(prompt) == .user else { return nil }
        guard let data = claimFile(file(session)) else { return nil }
        let shown = String(decoding: data, as: UTF8.self).split(separator: " ").map(String.init)
        guard let queue = store.queue, shown.count == 3, let time = AccountsBlock.parseDate(shown[2]) else { return nil }
        func isShown(_ topic: Topic, _ date: Date) -> Bool { [topic.rawValue, SwitchAt.timestamp(date)] == shown.prefix(2) }

        let what: String
        if let question = queue.question, isShown(.question, question.at) {
            let to = queue.name(question.to)
            what = "\(question.text) Switch to \(to) now?\" If this prompt says yes, run \(command("queue switch \(shellWord(to))")). If it names another account of the queue, use that one."
        } else if let stopped = queue.stopped, queue.state == .paused, isShown(.pause, stopped.at) {
            what = "\(QueueText.paused(stopped.text, queue))\" If this prompt says so, \(QueueText.howTo("resume", command("queue resume"), queue)). To change the queue instead, see the cswap-switch skill."
        } else if let order = queue.newOrder, isShown(.order, order.at) {
            what = "\(QueueText.whichOrder(order.text, queue))\" If this prompt agrees to an order, \(QueueText.howToOrder(command("queue set <the accounts in that order>"), queue))"
        } else {
            return nil
        }
        return "cswap queue: at \(QueueText.time(time, now: now())) the user was shown: \"\(what) \(ProposalText.ownWords) If you have asked the user something else since then, a yes can be meant for that: ask them again first. If this prompt does not answer it, go on with the prompt, and neither switch nor ask again."
    }

    /// SessionStart. The question may be in a session that nobody looks at. It does not count as asked here.
    func forNewSession() -> String? {
        let now = now()
        switch store.read() {
        case .none: return nil
        case .unreadable(let why): return "cswap queue: it is paused, because \(why). Nothing is switched."
        case .queue(let queue):
            guard queue.state != .ended else { return nil }
            if queue.isSingleSwitch { 
                let waits = queue.accounts.first { !queue.isInUse($0) && $0.needsLogin == true }.map {
                    " \(queue.name($0.id)) has to be signed in again before that. Tell the user to run \(QueueText.signIn($0.id, queue)) \(QueueText.inTerminal)."
                }
                return "cswap queue: a switch \(queue.singleText) is waiting, set up with `switch-at`.\(waits ?? "")"
            }
            var text = "cswap queue: \(queue.accounts.map { queue.name($0.id) + (queue.isInUse($0) ? " (in use)" : "") }.joined(separator: ", "))."
            if let next = queue.next(now) { text += " Next is \(queue.name(next.id))." }
            if queue.state == .paused { text += " It is paused, because \(queue.stopped?.text ?? "it was stopped").\(agreed("going on", QueueText.howTo("resume", "`queue resume`", queue) + ".", queue))" }
            if queue.rules.goOnWithoutAnswer, queue.state == .running { text += " It switches without asking." }
            if let order = queue.newOrder { text += " Open question about the order: \(order.text)\(agreed("an order", QueueText.howToOrder("`queue set`", queue), queue))" }
            if let question = queue.question { text += " Open question since \(QueueText.time(question.at, now: now)), which the user may not have seen: \(question.text)" }
            return text + " Switch, resume or change it only when the user says so."
        }
    }

    /// What an agreement means for a queue that goes on, or "".
    private func agreed(_ what: String, _ how: String, _ queue: Queue) -> String {
        queue.rules.goOnWithoutAnswer ? " If the user agrees to \(what), \(how)" : ""
    }

    /// StopFailure: the next account of the queue, or nil when cswap's own choice is to be proposed.
    /// `listed` gets what was read, if anything was.
    func afterLimit(_ reader: Reader, _ now: Date, listed: ([Account]) -> Void = { _ in }) -> (number: Int, name: String, text: String, isProposal: Bool)? {
        guard let stored = store.queue, stored.state == .running else { return nil }
        let accounts = (try? reader.accounts().get()) ?? []
        listed(accounts)
        let queue = accounts.isEmpty ? stored : stored.noting(accounts, now, line: store.line(of: stored.attempt), last: store.lastSwitches(1).last).queue
        guard queue.state == .running else { return nil }
        guard let id = queue.next(now)?.id else {
            // cswap does not know what the user has set for single accounts, so its own choice could be one that they keep back.
            guard !queue.isSingleSwitch, queue.accounts.contains(where: { !queue.isInUse($0) && queue.isKeptBack($0, now) }) else { return nil }
            let text = "cswap queue: a limit stopped this session. \(QueueText.noOther(queue, now)) Tell the user. \(ProposalText.consentSentence)\(QueueText.byName(queue, now).map { " If they name \($0) all the same, run \(command("queue switch <account>"))." } ?? "") \(ProposalText.ownWords)"
            return (0, queue.name(queue.inUse), text, false)
        }
        let number = accounts.one(id)?.number ?? 0, name = queue.name(id)
        let text = queue.rules.goOnWithoutAnswer
            ? "cswap queue: a limit stopped this session. The queue may switch to \(name) by itself at \(queue.leavesAt(now)), as the user has set it. Do not switch now."
            : "cswap queue: a limit stopped this session. Next in the queue is \(name). Ask the user. If they agree, run \(command("queue switch \(shellWord(name))")). \(ProposalText.consentSentence) \(ProposalText.ownWords)"
        return (number, name, text, true)
    }

    /// StopFailure, for cswap's own choice: what Claude is told in its place when the user keeps this account back, or nil.
    /// A limit and a skip belong to the account, so they count without a running queue too.
    /// `accounts` is empty when cswap cannot be read.
    func keptBack(_ target: AccountRef, _ accounts: [Account], _ now: Date) -> String? {
        let limits: [AccountLimits.Entry], name: String, why: String
        switch store.readLimits() {
        case .failure(let error): return instead(of: "account \(target.number) (\(target.email))", "what the user has set for single accounts is not known: \(error.why)", nil)
        case .success(let stored): limits = stored.accounts
        }
        guard limits.contains(where: { $0.account.email == target.email }) else { return nil }
        let queue = queue(accounts, now), holding = limits.current(accounts, queue, now)
        if accounts.isEmpty {
            // Without the usage and the resets it cannot be known, and the user has set something for this address.
            guard holding.contains(where: { $0.account.email == target.email && ($0.isSkipped || [$0.week, $0.always].contains { $0.map { $0.usual < LeaveRule.limit } ?? false }) }) else { return nil }
            (name, why) = ("account \(target.number) (\(target.email))", "the user has a limit or a skip for this address, and cswap cannot be read now")
        } else {
            guard let account = accounts.first(where: { $0.number == target.number && $0.email == target.email }) else { return nil }
            // As if it were in a queue, which knows what keeps an account back.
            var asked = Queue([account.id], inUse: accounts.active?.id ?? AccountID(email: ""), now: now)
            asked.limits = holding
            guard let reason = asked.keptBack(Queue.Entry(account.id, accounts, now), now) else { return nil }
            (name, why) = (AccountNames(accounts).name(account.id), "the user keeps it back (\(reason))")
        }
        return instead(of: name, why, queue.flatMap { $0.state == .paused ? $0 : nil })
    }

    /// What the user has set and what holds now, or nil when it cannot be read.
    func settings(_ accounts: [Account], _ now: Date) -> AccountChoice.Settings? {
        guard let stored = try? store.readLimits().get() else { return nil }
        let queue = queue(accounts, now), counts = queue.map { $0.state != .ended && !$0.isSingleSwitch } ?? false
        return .init(limits: stored.accounts.current(accounts, queue, now), rules: counts ? queue!.rules : Queue.Rules())
    }

    /// The queue as of now. It can know a reset that cswap does not report at this moment.
    private func queue(_ accounts: [Account], _ now: Date) -> Queue? {
        store.queue.map { accounts.isEmpty ? $0 : $0.noting(accounts, now, line: store.line(of: $0.attempt), last: store.lastSwitches(1).last).queue }
    }

    private func instead(of name: String, _ why: String, _ paused: Queue?) -> String {
        let pause = paused.map { " And \(QueueText.paused($0.stopped?.text ?? "it was stopped", $0))" } ?? ""
        return "cswap queue: a limit stopped this session. cswap would take \(name), but \(why), so do not propose it.\(pause) Tell the user. \(ProposalText.consentSentence) \(ProposalText.ownWords)"
    }
}

/// How many sessions of Claude Code are working. `claude agents --json` is documented and starts no session.
struct WorkingSessions: Sendable {
    static let timeout: TimeInterval = 3
    var runner: CommandRunner = ProcessRunner()

    private struct Session: Decodable { let sessionId: String?; let status: String? }

    /// nil when it cannot be found out.
    func count(without own: String) -> Int? {
        guard let result = try? runner.run("claude", ["agents", "--json"], timeout: Self.timeout), result.exitCode == 0,
              let sessions = try? JSONDecoder().decode([Session].self, from: result.stdout) else { return nil }
        return sessions.filter { $0.status == "busy" && $0.sessionId != own }.count
    }
}
