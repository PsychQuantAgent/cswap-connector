import Foundation

/// What the user asked for, from the command line or from the MCP tool.
public enum QueueCommand: Equatable, Sendable {
    case help, show
    case change(QueueChange, dryRun: Bool)
    /// Only the command line has it: no MCP tool switches an account.
    case switchTo(String)

    public static let usage = """
    usage: cswap-connector queue show
           cswap-connector queue set <account> <account> ... [--once]
           cswap-connector queue add <account> [--at <place>]
           cswap-connector queue remove <account>
           cswap-connector queue move <account> <place>
           cswap-connector queue rules [--ask-at <pct>] [--leave-at <pct>] [--go-on | --wait]
           cswap-connector queue switch <account>
           cswap-connector queue pause | resume | stop

    A list of accounts that are used in turn. The account whose week resets first comes
    first, and an account whose week has reset goes to the end. When it is time to switch,
    one line at the end of an answer asks the user. Without an answer the account stays,
    unless the queue is set to go on.

    <account> is its number in `cswap list`, its alias or its email address. An email
    address that two accounts have is refused; use the number then.

      show       the accounts in order, what is left, and what comes next
      set        set the order; on a queue that exists, the rules stay. --once: each
                 account is dropped when it is left, and the queue ends at the last one
      add        add an account at a place (from 1), or where its reset puts it
      rules      --ask-at    ask at this percentage of the week, 40 to 99 (default: 80).
                             It also asks at 95 and at --leave-at, and never above that
                 --leave-at  where an account is left: 40 to 99.9, or 100 for the limit
                             itself (default: 98). A queue that goes on switches there
                             and does not ask; one that waits asks there for the last
                             time (not at 100). An account that has used this much is
                             not offered; `queue switch` takes it, up to 99, when the
                             queue waits for answers
                 --go-on     switch without an answer from now on. Only when the user said so
                 --wait      switch only after an answer (default)
      switch     switch to this account now. Only after the user agreed to it
      pause      ask nothing and switch nothing until `resume`
      stop       end the queue; the account in use stays

    set, add, remove, move and rules take --dry-run: show the result and store nothing.

    Exit codes: 0 done, 2 refused, 3 or 4 not switched, 6 the switch failed or it is too
    early for one, 7 cswap or the queue cannot be read, 9 not stored or not registered.
    """

    public static func parse(_ arguments: [String]) -> Result<QueueCommand, SwitchAtArgumentError> {
        func fail(_ message: String) -> Result<QueueCommand, SwitchAtArgumentError> { .failure(SwitchAtArgumentError(message: message)) }
        guard let name = arguments.first else { return fail("say what to do: show, set, add, remove, move, rules, switch, pause, resume or stop; `queue --help` explains them") }
        if ["--help", "-h", "help"].contains(name) { return .success(.help) }

        var names: [String] = [], values: [String: String] = [:], flags: Set<String> = []
        let allowed: (values: Set<String>, flags: Set<String>) = switch name {
        case "set": ([], ["--once", "--dry-run"])
        case "add": (["--at"], ["--dry-run"])
        case "remove", "move": ([], ["--dry-run"])
        case "rules": (["--ask-at", "--leave-at"], ["--go-on", "--wait", "--dry-run"])
        default: ([], [])
        }
        var rest = arguments.dropFirst()
        while let word = rest.popFirst() {
            if !word.hasPrefix("--") {
                names.append(word)
            } else if allowed.flags.contains(word) {
                flags.insert(word)
            } else if allowed.values.contains(word) {
                guard let value = rest.popFirst(), !value.hasPrefix("--") else { return fail("\(word) needs a value") }
                guard values.updateValue(value, forKey: word) == nil else { return fail("\(word) is given twice") }
            } else {
                return fail("queue \(name) does not know \(word)")
            }
        }
        func change(_ change: QueueChange) -> Result<QueueCommand, SwitchAtArgumentError> { .success(.change(change, dryRun: flags.contains("--dry-run"))) }
        func expects(_ count: Int, _ what: String) -> SwitchAtArgumentError? { names.count == count ? nil : SwitchAtArgumentError(message: "queue \(name) needs \(what)") }

        switch name {
        case "set": return change(.set(names, once: flags.contains("--once")))
        case "add":
            if let error = expects(1, "one account") { return .failure(error) }
            guard let at = values["--at"] else { return change(.add(names[0], place: nil)) }
            return Int(at).map { change(.add(names[0], place: $0)) } ?? fail("--at must be a place, counted from 1")
        case "remove": return expects(1, "one account").map { .failure($0) } ?? change(.remove(names[0]))
        case "move":
            guard names.count == 2, let place = Int(names[1]) else { return fail("queue move needs an account and its new place, counted from 1") }
            return change(.move(names[0], place: place))
        case "rules":
            if let error = expects(0, "options, not names") { return .failure(error) }
            var numbers: [String: Double] = [:]
            for (option, text) in values {
                guard let number = Double(text) else { return fail("\(option) needs a percentage") }
                numbers[option] = number
            }
            guard !flags.isSuperset(of: ["--go-on", "--wait"]) else { return fail("--go-on and --wait cannot be combined") }
            return change(.rules(askAt: numbers["--ask-at"], leaveAt: numbers["--leave-at"], goOn: flags.contains("--go-on") ? true : flags.contains("--wait") ? false : nil))
        case "switch": return expects(1, "one account").map { .failure($0) } ?? .success(.switchTo(names[0]))
        case "show", "pause", "resume", "stop":
            if let error = expects(0, "nothing else") { return .failure(error) }
            return name == "show" ? .success(.show) : change(name == "pause" ? .pause : name == "resume" ? .resume : .stop)
        default: return fail("queue does not know `\(name)`; `queue --help` explains it")
        }
    }
}

extension QueueSwitch {
    /// For the command line. The MCP server calls `show` and `change` itself, and never `answer`.
    public func run(_ arguments: [String]) -> SwitchAtOutcome {
        switch QueueCommand.parse(arguments) {
        case .failure(let error): return SwitchAtOutcome(exit: .badArguments, line: error.message)
        case .success(.help): return SwitchAtOutcome(exit: .switched, line: QueueCommand.usage)
        case .success(.show): return SwitchAtOutcome(exit: .switched, line: show().text)
        case .success(.change(let change, let dryRun)): return self.change(change, dryRun: dryRun)
        case .success(.switchTo(let account)): return answer(account)
        }
    }

    // MARK: - Showing

    /// How old the stored usage can be before it is read again.
    static let fresh: TimeInterval = 300

    /// The text for the user, and the same facts as JSON.
    public func show() -> (text: String, json: String) {
        func only(_ text: String, _ state: String) -> (text: String, json: String) { (text, jsonString(["state": state, "text": text])) }
        let stored: Queue
        switch store.read() {
        case .none: return only(QueueText.howToBegin + (old.exists ? "\n\(QueueText.capitalized(OldRegistration.refusal))." : ""), "none")
        case .unreadable(let why): return only(Self.unreadable(why).line, "unreadable")
        case .queue(let queue): stored = queue
        }
        let time = now()
        var queue = stored, trouble: String?
        if stored.state != .ended, stored.readAt.map({ time.timeIntervalSince($0) > Self.fresh }) ?? true {
            switch reader.accounts() {
            case .failure(let failure): trouble = failure.message
            // When the lock is not free, someone else brings the file up to date.
            case .success(let accounts): queue = store.withLock(waiting: 1) { update(stored, accounts) }.flatMap { $0 } ?? store.queue ?? stored
            }
        }
        var text = QueueText.show(queue, time, trouble: trouble)
        let last = store.lastSwitches(5)
        if let line = QueueText.lastSwitches(last, queue.names, time) { text += "\n\(line)" }
        if queue.state == .ended { text += "\n\(QueueText.howToBegin)" }
        return (text, QueueText.json(queue, time, trouble: trouble, last: last))
    }

    // MARK: - Changing

    /// Gets the text that the user has to agree to, or nil when the change needs no agreement, and what it would be an
    /// agreement to. Returns why it was not agreed to.
    public typealias Consent = (_ text: String?, _ subject: String) -> String?

    /// Without `consent` nothing is asked: who runs the command has decided.
    public func change(_ change: QueueChange, dryRun: Bool = false, consent: Consent = { _, _ in nil }) -> SwitchAtOutcome {
        if let wrong = change.wrongNumber { return SwitchAtOutcome(exit: .badArguments, line: wrong) }
        if case .set = change, old.exists { return SwitchAtOutcome(exit: .agentFailed, line: OldRegistration.refusal) }
        // Nothing is created for a dry run or for a change to a queue that is not there.
        if dryRun { return changeLocked(change, dryRun: true, consent) }
        if case .set = change {} else if case .none = store.read() { return SwitchAtOutcome(exit: .badArguments, line: "there is no queue; set one first with `queue set`") }
        return store.withLock(waiting: Self.wait, creating: true) { changeLocked(change, dryRun: false, consent) } ?? Self.busy
    }

    private func changeLocked(_ change: QueueChange, dryRun: Bool, _ consent: Consent) -> SwitchAtOutcome {
        let time = now()
        var before: Queue?
        switch store.read() {
        case .none: break
        case .unreadable(let why):
            guard change == .stop, !dryRun else { return Self.unreadable(why) }
            guard let aside = store.setAside(time) else { return SwitchAtOutcome(exit: .agentFailed, line: "\(store.file.path) cannot be renamed") }
            let removed = !agent.isRegistered || agent.remove()
            return SwitchAtOutcome(exit: removed ? .switched : .agentFailed, line: "The file was renamed to \(aside.path). \(QueueText.howToBegin)" + (removed ? "" : "\n\(QueueAgent.notStopped)"))
        case .queue(let queue): before = queue
        }

        var accounts: [Account] = [], trouble: String?
        if change != .stop, change != .pause {
            switch reader.accounts() {
            case .success(let list): accounts = list
            case .failure(let failure):
                trouble = failure.message
                if change.needsAccounts { return SwitchAtOutcome(exit: .cannotRead, line: "nothing was changed, because the accounts cannot be read: \(failure.message)") }
            }
        }
        var current = before
        if let queue = before, !accounts.isEmpty { current = dryRun ? queue.noting(accounts, time).queue : look(queue, accounts, time).queue }

        let shown = before.flatMap { $0.state == .ended ? nil : $0.names }
        switch Queue.changing(current, change, accounts, shown: shown, recent: store.recentSwitches(time), time) {
        case .failure(let refusal):
            if !dryRun, let current { commit(current, before: before) }
            return SwitchAtOutcome(exit: .badArguments, line: refusal.text)
        case .success(let changed):
            let next = changed.queue
            if !dryRun, let refusal = consent(QueueText.agreement(from: current, to: next), Self.subject(changed.change, of: current)) {
                return SwitchAtOutcome(exit: .badArguments, line: refusal)
            }
            let problem = dryRun ? nil : store(next, before: before)
            if let problem, !problem.stored { return SwitchAtOutcome(exit: .agentFailed, line: "nothing was changed: \(problem.text)") }
            func shown(_ queue: Queue?) -> String { queue.map { QueueText.show($0, time, trouble: trouble) } ?? "No queue." }
            var parts = ["Before:\n\(shown(current))", "After:\n\(shown(next))"] + changed.notes
            if dryRun { parts.append("This was a dry run: nothing is stored.") }
            if let problem { parts.append(problem.text) }
            return SwitchAtOutcome(exit: problem == nil ? .switched : .agentFailed, line: parts.joined(separator: "\n\n"))
        }
    }

    /// Everything that a yes to `change` depends on, with exact numbers. The usage and the resets are not part of it, and
    /// neither is the order: the queue changes it after a reset, and when the user does, `edition` is another one.
    private static func subject(_ change: QueueChange, of queue: Queue?) -> String {
        guard let queue else { return "\(change)" }
        return "\(change), \(queue.edition?.uuidString ?? "-"), \(queue.state), \(queue.once), \(queue.rules), \(queue.inUse.stored), \(queue.accounts.map(\.id.stored).sorted())"
    }

    struct Problem {
        let text: String
        /// The change is stored all the same.
        let stored: Bool
    }

    /// Stores the changed queue and lets launchd start looks, or not any more. Returns nil when all of it worked.
    private func store(_ next: Queue?, before: Queue?) -> Problem? {
        guard let next else {
            let runs = before.flatMap { $0.state == .ended ? nil : $0 }
            if let runs { leave(runs, "cancelled", now()) }
            guard store.remove() else {
                if runs?.once == true { reports.takeBack() }
                return Problem(text: "\(store.file.path) cannot be removed", stored: false)
            }
            let starts = agent.isRegistered || before?.needsAgent == true
            return !starts || agent.remove() ? nil : Problem(text: QueueAgent.notStopped, stored: true)
        }
        let starts = next.needsAgent && !agent.isRegistered
        if starts, let error = agent.register() { return Problem(text: error, stored: false) }
        if let error = commit(next, before: before) {
            if starts { _ = agent.remove() }
            return Problem(text: error, stored: false)
        }
        if !next.needsAgent, agent.isRegistered, !agent.remove() { return Problem(text: QueueAgent.notStopped, stored: true) }
        return nil
    }
}

extension QueueStore {
    /// The newest last.
    func lastSwitches(_ count: Int) -> [SwitchRecord] {
        guard let text = try? String(contentsOf: history, encoding: .utf8) else { return [] }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return text.split(separator: "\n").suffix(count).compactMap { try? decoder.decode(SwitchRecord.self, from: Data($0.utf8)) }
    }
}
