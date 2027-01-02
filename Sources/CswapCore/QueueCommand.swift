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
           cswap-connector queue limit --default <pct>
           cswap-connector queue remind <account> [<pct> ...] [--before-reset] | --none
           cswap-connector queue skip <account>
           cswap-connector queue switch <account>
           cswap-connector queue undo
           cswap-connector queue pause | resume | stop

    A switch queue: a list of accounts that are used in turn. At the limit of the account in
    use, the queue switches to the next one by itself. The account whose week resets first
    comes first, and an account whose week has reset goes to the end.

    <account> is its number in `cswap list`, its alias or its email address. An email
    address that two accounts have is refused; use the number then.

      show       the accounts as a line: in use, waiting, resting; and what comes next
      set        set the order. --once: each account is dropped when it is left, and the
                 queue ends at the last one
      add        add an account at a place (from 1), or where its reset puts it
      limit      how much of its week this account may be used: 10 to 99.9, or 100 for the
                 limit itself. The queue leaves it there, and an account that has used this
                 much is not offered. It belongs to the account and stays when the queue ends
                 --last-day   in the last 24 hours before its weekly reset (default: the same)
                 --last-hour  in the last hour (default: 100)
                 --this-week  only until its weekly reset
                 --none       without one again; with --this-week also not skipped any more
                 --default    for every account without one of its own: 40 to 99.9, or 100
                              (98 when nobody has set it). It belongs to the queue and ends with it
      remind     tell the user when this account, while it is in use, has used so much of its
                 week. It only tells, and the switch comes at the limit all the same. Without
                 a reminder nothing is said
                 --before-reset  also 2 days, 1 day and 12 hours before its quota expires,
                                 while another account is in use
                 --none          without one again
      skip       leave this account out until its weekly reset; it keeps its place
      switch     switch to this account now. Only after the user agreed to it
      undo       take back the last change of the order, a limit, a reminder or a skip, and
                 the last pause, resume or stop. Once more brings it back
      pause      say nothing and switch nothing until `resume`
      stop       end the queue; the account in use stays

    Every change but pause, resume and stop takes --dry-run: show the result, store nothing.

    Exit codes: 0 done, 2 refused, 3 or 4 not switched, 6 the switch failed or it is too
    early for one, 7 cswap or the queue cannot be read, 9 not stored or not registered.
    """

    /// Until 0.10 the queue asked before each switch, and these set when.
    static let noRules = "a queue has no rules any more: it switches by itself at the limits. --leave-at is now `queue limit --default <pct>`, --ask-at is a reminder for one account, `queue remind <account> <pct>`, and --go-on and --wait are gone"

    public static func parse(_ arguments: [String]) -> Result<QueueCommand, SwitchAtArgumentError> {
        func fail(_ message: String) -> Result<QueueCommand, SwitchAtArgumentError> { .failure(SwitchAtArgumentError(message: message)) }
        guard let name = arguments.first else { return fail("say what to do: show, set, add, remove, move, limit, remind, skip, undo, switch, pause, resume or stop; `queue --help` explains them") }
        if ["--help", "-h", "help"].contains(name) { return .success(.help) }

        if name == "rules" { return fail(noRules) }
        var names: [String] = [], values: [String: String] = [:], flags: Set<String> = []
        let allowed: (values: Set<String>, flags: Set<String>) = switch name {
        case "set": ([], ["--once", "--dry-run"])
        case "add": (["--at"], ["--dry-run"])
        case "remove", "move", "skip", "undo": ([], ["--dry-run"])
        case "limit": (["--last-day", "--last-hour", "--default"], ["--none", "--this-week", "--dry-run"])
        case "remind": ([], ["--before-reset", "--none", "--dry-run"])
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
            if let text = values["--default"] {
                guard names.isEmpty, values.count == 1, !isNone, !week else { return fail("--default is for every account without a limit of its own, so name only its percentage") }
                return Double(text).flatMap { $0.isFinite ? change(.defaultLimit($0)) : nil } ?? fail("--default needs a percentage")
            }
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
        case "remind":
            let isNone = flags.contains("--none"), before = flags.contains("--before-reset")
            guard let account = names.first, !isNone || names.count == 1 && !before else { return fail("queue remind needs an account and when to remind, or an account and --none") }
            if isNone { return change(.remind(account, nil)) }
            let percents = names.dropFirst().compactMap { Double($0) }
            guard percents.count == names.count - 1 else { return fail("queue remind needs percentages after the account") }
            return change(.remind(account, AccountReminder(at: percents, beforeReset: before)))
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
        case .none: return only(QueueText.howToBegin + (otherLimits(nil).map { "\n\($0)" } ?? "") + (old.refusal().map { "\n\(QueueText.capitalized($0))." } ?? ""), "none")
        case .unreadable(let why): return only(Self.unreadable(why).line, "unreadable")
        case .queue(let queue): stored = queue
        }
        let time = now()
        var queue = stored, trouble: String?
        if stored.state != .ended, store.isOpen(stored, time) || stored.isStoredForOlder || stored.readAt.map({ time.timeIntervalSince($0) > Self.fresh }) ?? true {
            switch reader.accounts() {
            case .failure(let failure): trouble = failure.message
            // When the lock is not free, someone else brings the file up to date.
            case .success(let accounts): queue = store.withLock(waiting: 1) { update(stored, accounts) }.flatMap { $0 } ?? store.queue ?? stored
            }
        }
        var text = QueueText.show(queue, time, trouble: trouble)
        let other = otherLimits(queue)
        if let other { text += "\n\(other)" }
        // A paused queue does not switch anyway, and `resume` brings the job back.
        if queue.state == .running, queue.needsAgent, !agent.isRegistered { text += "\nIt does not switch by itself now, because its LaunchAgent is missing. The next session start brings it back." }
        let last = store.lastSwitches(5)
        if let line = QueueText.lastSwitches(last, queue.names, time) { text += "\n\(line)" }
        if queue.state == .ended { text += "\n\(QueueText.howToBegin)" }
        return (text, QueueText.json(queue, time, trouble: trouble, last: last, otherLimits: other))
    }

    /// The limits that the lines of the queue do not show: of accounts outside it, or all when there is none.
    /// Without a queue only cswap knows how the accounts are called now, and whether their week is over.
    private func otherLimits(_ queue: Queue?) -> String? {
        let other = QueueText.outside(queue, (try? store.readLimits().get().accounts) ?? [])
        guard !other.isEmpty else { return nil }
        // A queue has the names and the resets from its last look, and one that has ended looks no more.
        let isLive = queue.map { $0.state != .ended } ?? false, accounts = isLive ? [] : (try? reader.accounts().get()) ?? []
        return QueueText.limits(other.current(accounts, queue, now()), accounts, outside: queue, now())
    }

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
            guard let aside = store.setAside(time) else { return SwitchAtOutcome(exit: .agentFailed, line: "the files in \(store.folder.path) cannot be renamed") }
            let removed = !agent.isRegistered || agent.remove()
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
        if let queue = before, !accounts.isEmpty { current = dryRun ? queue.noting(accounts, time, line: store.line(of: queue.attempt), last: store.lastSwitches(1).last).queue : look(queue, accounts, time).queue }

        switch Queue.changing(current, change, accounts, shown: before?.shown, recent: store.recentSwitches(time), lastSwitch: store.lastSwitches(1).last, limits: limits, time) {
        case .failure(let refusal):
            // The new numbers too: a name is refused only once, and `queue show` has them. A dry run has no lock.
            if !dryRun, let current { commit(current, before: before) }
            if dryRun, let before, !accounts.isEmpty { _ = store.withLock(waiting: 0) { update(before, accounts) } }
            return SwitchAtOutcome(exit: .badArguments, line: refusal.text)
        case .success(let changed):
            let next = changed.queue
            if !dryRun, let refusal = consent(QueueText.agreement(from: current, to: next, time), Self.subject(changed, of: current, limits)) {
                return SwitchAtOutcome(exit: .badArguments, line: refusal)
            }
            var problem: Problem?, noUndo: String?
            if !dryRun {
                // One that has ended is no difference. But it stays in the file until its account gets another one: cswap can be wrong about a reset for a moment.
                func holding(_ limits: [AccountLimits.Entry]) -> [AccountLimits.Entry] { limits.current(accounts, current, time) }
                // What is taken back is taken back, also when cswap says at this moment that it has ended.
                let isOther = changed.change == .undo ? changed.limits != limits.accounts : !holding(changed.limits).isSame(as: holding(limits.accounts))
                (problem, noUndo) = store(changed, isOther: isOther, current: current, before: before, limits, time)
            }
            if let problem, !problem.stored { return SwitchAtOutcome(exit: .agentFailed, line: "nothing was changed: \(problem.text)") }
            func shown(_ queue: Queue?, _ limits: [AccountLimits.Entry]) -> String {
                ([queue.map { QueueText.show($0, time, trouble: trouble) } ?? "No queue."]
                    + [QueueText.limits(QueueText.outside(queue, limits).current(accounts, current, time), accounts, outside: queue, time)].compactMap(\.self)).joined(separator: "\n")
            }
            var parts = ["Before:\n\(shown(current, limits.accounts))", "After:\n\(shown(next, changed.limits))"] + changed.notes + [noUndo].compactMap(\.self)
            if dryRun { parts.append("This was a dry run: nothing is stored.") }
            if let problem { parts.append(problem.text) }
            return SwitchAtOutcome(exit: problem == nil ? .switched : .agentFailed, line: parts.joined(separator: "\n\n"))
        }
    }

    /// Everything that a yes to `change` depends on, with exact numbers. The usage and the resets are not part of it, and
    /// neither is the order: the queue changes it after a reset, and when the user does, `edition` is another one.
    private static func subject(_ changed: ChangedQueue, of queue: Queue?, _ limits: AccountLimits) -> String {
        var change = "\(changed.change), \(limits.accounts)", end: Date?
        switch changed.change {
        case .undo: change += ", \(limits.last?.id.uuidString ?? "-")"
        // The week that is meant, by its end.
        case .limit(let account, .some, week: true): end = changed.limits.of(AccountID(stored: account))?.until
        default: break
        }
        if let queue { change += ", \(queue.edition?.uuidString ?? "-"), \(queue.state), \(queue.once), \(queue.rules), \(queue.inUse.stored), \(queue.accounts.map(\.id.stored).sorted())" }
        // A new queue begins with the account in use, and one that has ended does not say which one that is now.
        if let new = changed.queue { change += ", begins with \(new.inUse.stored)" }
        return Agreement.subject(change, end: end)
    }

    struct Problem {
        let text: String
        /// The change is stored all the same.
        let stored: Bool
    }

    /// The limits and what `undo` needs are written first, in one file. When the queue is not stored after that, they are written back.
    /// After a crash in between, the limits are the new ones, and `undo` takes them back.
    /// `isOther`: the limits that hold are others than before. Returns the problem, and what to say when only the way back is missing.
    private func store(_ changed: ChangedQueue, isOther: Bool, current: Queue?, before: Queue?, _ limits: AccountLimits, _ now: Date) -> (Problem?, String?) {
        var next = changed.queue, noUndo: String?
        let old = Queue.undoable(current), new = Queue.undoable(next)
        var same = new
        same?.edition = old?.edition
        same?.limits = old?.limits ?? []
        let isNew = same != old || isOther
        if isNew {
            let last = AccountLimits.Last(id: UUID(), at: now, command: changed.change.command, queue: old, accounts: limits.accounts, edition: new?.edition,
                                          after: new?.accounts.map(\.id) ?? [], isState: changed.change == .undo ? limits.last?.isState == true : changed.change.isState)
            if let error = store.save(AccountLimits(accounts: changed.limits, last: last)) {
                let text = "\(store.limitsFile.path) cannot be written: \(error)"
                // `stop` and `pause` above all must not fail because of that.
                guard changed.limits == limits.accounts else { return (Problem(text: text, stored: false), nil) }
                noUndo = "`queue undo` cannot take this back, because \(text)."
            }
        } else {
            // The last change is still the one before.
            next?.edition = current?.edition
        }
        let problem = next == nil && before == nil ? nil : store(next, before: before, now)
        guard problem?.stored == false else {
            // The report of its end is not true any more.
            if changed.change == .undo, old == nil, new?.once == true, let end = limits.last?.at { reports.takeBack(endedAt: end) }
            return (problem, noUndo)
        }
        if isNew, noUndo == nil, let error = store.save(limits), let problem {
            return (Problem(text: "\(problem.text). The limits are the new ones all the same, because they cannot be written back: \(error)", stored: false), nil)
        }
        return (problem, nil)
    }

    /// Stores the changed queue and lets launchd start looks, or not any more. Returns nil when all of it worked.
    private func store(_ next: Queue?, before: Queue?, _ now: Date) -> Problem? {
        guard let next else {
            let runs = before.flatMap { $0.state == .ended ? nil : $0 }
            if let runs { leave(runs, "cancelled", now) }
            guard store.remove() else {
                if runs?.once == true { reports.takeBack() }
                return Problem(text: "\(store.file.path) cannot be removed", stored: false)
            }
            let starts = agent.isRegistered || before?.needsAgent == true
            return !starts || agent.remove() ? nil : Problem(text: QueueAgent.notStopped, stored: true)
        }
        // A paused queue switches nothing, so it needs no job: `pause` must not fail because there can be none.
        let runs = next.needsAgent && next.state == .running, starts = runs && !agent.isRegistered
        if starts, let error = agent.register() { return Problem(text: error, stored: false) }
        if let error = commit(next, before: before) {
            if starts { _ = agent.remove() }
            return Problem(text: error, stored: false)
        }
        // `commit` can have changed the program of the job.
        if runs, !agent.isRegistered { return Problem(text: "the queue does not go on by itself now, because launchd did not start its looks again; the next session start tries it once more", stored: true) }
        if !next.needsAgent, agent.isRegistered, !agent.remove() { return Problem(text: QueueAgent.notStopped, stored: true) }
        return nil
    }
}
