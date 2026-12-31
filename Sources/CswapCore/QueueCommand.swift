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
           cswap-connector queue limit <account> <pct> [--last-day <pct>] [--last-hour <pct>] [--this-week]
           cswap-connector queue limit <account> --none [--this-week]
           cswap-connector queue skip <account>
           cswap-connector queue rules [--ask-at <pct>] [--leave-at <pct>] [--go-on | --wait]
           cswap-connector queue switch <account>
           cswap-connector queue undo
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
      limit      how much of its week this account may be used, in place of --leave-at:
                 10 to 99.9, or 100 for the limit itself. It belongs to the account and
                 stays when the queue ends
                 --last-day   in the last 24 hours before its weekly reset (default: the same)
                 --last-hour  in the last hour (default: 100)
                 --this-week  only until its weekly reset
                 --none       without one again; with --this-week also not skipped any more
      skip       leave this account out until its weekly reset; it keeps its place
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
      undo       take back the last change of the order, the rules, a limit or a skip, and
                 the last pause, resume or stop. Once more brings it back
      pause      ask nothing and switch nothing until `resume`
      stop       end the queue; the account in use stays

    Every change but pause, resume and stop takes --dry-run: show the result, store nothing.

    Exit codes: 0 done, 2 refused, 3 or 4 not switched, 6 the switch failed or it is too
    early for one, 7 cswap or the queue cannot be read, 9 not stored or not registered.
    """

    public static func parse(_ arguments: [String]) -> Result<QueueCommand, SwitchAtArgumentError> {
        func fail(_ message: String) -> Result<QueueCommand, SwitchAtArgumentError> { .failure(SwitchAtArgumentError(message: message)) }
        guard let name = arguments.first else { return fail("say what to do: show, set, add, remove, move, limit, skip, rules, undo, switch, pause, resume or stop; `queue --help` explains them") }
        if ["--help", "-h", "help"].contains(name) { return .success(.help) }

        var names: [String] = [], values: [String: String] = [:], flags: Set<String> = []
        let allowed: (values: Set<String>, flags: Set<String>) = switch name {
        case "set": ([], ["--once", "--dry-run"])
        case "add": (["--at"], ["--dry-run"])
        case "remove", "move", "skip", "undo": ([], ["--dry-run"])
        case "limit": (["--last-day", "--last-hour"], ["--none", "--this-week", "--dry-run"])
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
        case "skip": return expects(1, "one account").map { .failure($0) } ?? change(.skip(names[0]))
        case "limit":
            let isNone = flags.contains("--none"), week = flags.contains("--this-week")
            guard names.count == (isNone ? 1 : 2), !isNone || values.isEmpty else { return fail("queue limit needs an account and its percentage, or an account and --none") }
            if isNone { return change(.limit(names[0], nil, week: week)) }
            var steps: [String: Double] = [:]
            for (option, text) in values.merging(["the limit": names[1]], uniquingKeysWith: { $1 }) {
                guard let number = Double(text), number.isFinite else { return fail("\(option) needs a percentage") }
                steps[option] = number
            }
            return change(.limit(names[0], AccountLimit(steps["the limit"]!, lastDay: steps["--last-day"], lastHour: steps["--last-hour"]), week: week))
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
        case "show", "undo", "pause", "resume", "stop":
            if let error = expects(0, "nothing else") { return .failure(error) }
            return name == "show" ? .success(.show) : change(name == "undo" ? .undo : name == "pause" ? .pause : name == "resume" ? .resume : .stop)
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
        case .none: return only(QueueText.howToBegin + (limitsText.map { "\n\($0)" } ?? "") + (old.refusal().map { "\n\(QueueText.capitalized($0))." } ?? ""), "none")
        case .unreadable(let why): return only(Self.unreadable(why).line, "unreadable")
        case .queue(let queue): stored = queue
        }
        let time = now()
        var queue = stored, trouble: String?
        if stored.state != .ended, store.isOpen(stored, time) || stored.readAt.map({ time.timeIntervalSince($0) > Self.fresh }) ?? true {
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

    private var limitsText: String? { (try? store.readLimits().get()).flatMap { QueueText.limits($0.accounts, now()) } }

    // MARK: - Changing

    /// Gets the text that the user has to agree to, or nil when the change needs no agreement, and what it would be an
    /// agreement to. Returns why it was not agreed to.
    public typealias Consent = (_ text: String?, _ subject: String) -> String?

    /// Without `consent` nothing is asked: who runs the command has decided.
    public func change(_ change: QueueChange, dryRun: Bool = false, consent: Consent = { _, _ in nil }) -> SwitchAtOutcome {
        if let wrong = change.wrongNumber { return SwitchAtOutcome(exit: .badArguments, line: wrong) }
        if case .set = change, let why = old.refusal() { return SwitchAtOutcome(exit: .agentFailed, line: why) }
        // Nothing is created for a dry run or for a change to a queue that is not there.
        if dryRun { return changeLocked(change, dryRun: true, consent) }
        if change.needsQueue, case .none = store.read() { return SwitchAtOutcome(exit: .badArguments, line: "there is no queue; set one first with `queue set`") }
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
            let removed = (!agent.isRegistered || agent.remove()) && store.remove()
            return SwitchAtOutcome(exit: removed ? .switched : .agentFailed, line: "\(aside.count == 1 ? "The file was" : "The files were") renamed to \(aside.map(\.path).joined(separator: " and ")). \(QueueText.howToBegin)" + (removed ? "" : "\n\(QueueAgent.notStopped)"))
        case .queue(let queue): before = queue
        }

        let limits = (try? store.readLimits().get()) ?? AccountLimits()
        var accounts: [Account] = [], trouble: String?
        if change != .stop, change != .pause {
            // The user may have just agreed to this: one slow answer of cswap must not cost them their yes.
            switch change.needsAccounts ? reader.accountsTwice() : reader.accounts() {
            case .success(let list): accounts = list
            case .failure(let failure):
                trouble = failure.message
                if change.needsAccounts { return SwitchAtOutcome(exit: .cannotRead, line: "nothing was changed, because the accounts cannot be read: \(failure.message); \(QueueText.sameYes)") }
            }
        }
        var current = before
        if let queue = before, !accounts.isEmpty { current = dryRun ? queue.noting(accounts, time, line: store.line(of: queue.attempt)).queue : look(queue, accounts, time).queue }

        switch Queue.changing(current, change, accounts, shown: before?.shown, recent: store.recentSwitches(time), limits: limits, time) {
        case .failure(let refusal):
            // The new numbers too: a name is refused only once, and `queue show` has them. A dry run has no lock.
            if !dryRun, let current { commit(current, before: before) }
            if dryRun, let before, !accounts.isEmpty { _ = store.withLock(waiting: 0) { update(before, accounts) } }
            return SwitchAtOutcome(exit: .badArguments, line: refusal.text)
        case .success(let changed):
            let next = changed.queue
            if !dryRun, let refusal = consent(QueueText.agreement(from: current, to: next, time), Self.subject(changed.change, of: current, limits)) {
                return SwitchAtOutcome(exit: .badArguments, line: refusal)
            }
            let problem = dryRun ? nil : store(changed, current: current, before: before, limits, time)
            if let problem, !problem.stored { return SwitchAtOutcome(exit: .agentFailed, line: "nothing was changed: \(problem.text)") }
            func shown(_ queue: Queue?, _ limits: [AccountLimits.Entry]) -> String {
                queue.map { QueueText.show($0, time, trouble: trouble) } ?? (["No queue."] + [QueueText.limits(limits, time)].compactMap(\.self)).joined(separator: "\n")
            }
            var parts = ["Before:\n\(shown(current, limits.accounts))", "After:\n\(shown(next, changed.limits))"] + changed.notes
            if dryRun { parts.append("This was a dry run: nothing is stored.") }
            if let problem { parts.append(problem.text) }
            return SwitchAtOutcome(exit: problem == nil ? .switched : .agentFailed, line: parts.joined(separator: "\n\n"))
        }
    }

    /// Everything that a yes to `change` depends on, with exact numbers. The usage and the resets are not part of it, and
    /// neither is the order: the queue changes it after a reset, and when the user does, `edition` is another one.
    private static func subject(_ change: QueueChange, of queue: Queue?, _ limits: AccountLimits) -> String {
        let change = "\(change)\(change == .undo ? " of \(limits.last?.id.uuidString ?? "-")" : ""), \(limits.accounts)"
        guard let queue else { return change }
        return "\(change), \(queue.edition?.uuidString ?? "-"), \(queue.state), \(queue.once), \(queue.rules), \(queue.inUse.stored), \(queue.accounts.map(\.id.stored).sorted())"
    }

    struct Problem {
        let text: String
        /// The change is stored all the same.
        let stored: Bool
    }

    /// The limits and what `undo` needs are written first, in one file. When the queue is not stored after that, they are written back.
    /// After a crash in between, the limits are the new ones, and `undo` takes them back.
    private func store(_ changed: ChangedQueue, current: Queue?, before: Queue?, _ limits: AccountLimits, _ now: Date) -> Problem? {
        let next = changed.queue
        var same = next
        same?.edition = current?.edition
        let isNew = same != current || changed.limits != limits.accounts
        if isNew {
            let last = AccountLimits.Last(id: UUID(), at: now, command: changed.change.command, queue: current.flatMap { $0.state == .ended ? nil : $0 }, accounts: limits.accounts,
                                          after: next?.accounts.map(\.id) ?? [], isState: changed.change == .undo ? limits.last?.isState == true : changed.change.isState)
            if let error = store.save(AccountLimits(accounts: changed.limits, last: last)) { return Problem(text: "\(store.limitsFile.path) cannot be written: \(error)", stored: false) }
        }
        let problem = next == nil && before == nil ? nil : store(next, before: before)
        if isNew, let problem, !problem.stored, let error = store.save(limits) {
            return Problem(text: "\(problem.text). The limits are the new ones all the same, because they cannot be written back: \(error)", stored: false)
        }
        return problem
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
        // A program that knows no limits would take the job away, because it cannot read the queue any more.
        if next.needsAgent, !starts, next.needsLimits { agent.refresh(every: next.every) }
        if !next.needsAgent, agent.isRegistered, !agent.remove() { return Problem(text: QueueAgent.notStopped, stored: true) }
        return nil
    }
}
