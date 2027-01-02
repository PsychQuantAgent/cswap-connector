import Foundation

/// One change that the user asked for. The command and the MCP tool both make one of these, so every check exists once.
public enum QueueChange: Equatable, Sendable {
    case set([String], once: Bool)
    /// Places count from 1. Without one, the reset gives it.
    case add(String, place: Int?)
    case remove(String)
    case move(String, place: Int)
    /// The limit of every account that has none of its own.
    case defaultLimit(Double)
    /// Without a limit, the one that is there is removed. `week`: for this week only.
    case limit(String, AccountLimit?, week: Bool)
    /// Until its weekly reset the account is not offered.
    case skip(String)
    /// Without a reminder, the one that is there is removed.
    case remind(String, AccountReminder?)
    case undo
    case pause, resume, stop

    /// These need the usage and the resets; the others work without cswap.
    var needsAccounts: Bool {
        switch self {
        case .set, .add, .resume, .limit, .skip, .remind, .undo: true
        default: false
        }
    }

    /// These are about accounts, or bring a queue back, so they need none.
    var needsQueue: Bool {
        switch self {
        case .set, .limit, .remind, .undo: false
        default: true
        }
    }

    /// About whether the queue runs, and not about what is in it.
    var isState: Bool { [.pause, .resume, .stop].contains(self) }

    /// The command that does the same.
    var command: String {
        func number(_ name: String, _ value: Double?) -> String { value.map { " \(name) \(Int(exactly: $0).map(String.init) ?? String($0))" } ?? "" }
        let words = switch self {
        case .set(let accounts, let once): "set \(accounts.map(shellWord).joined(separator: " "))\(once ? " --once" : "")"
        case .add(let account, let place): "add \(shellWord(account))\(place.map { " --at \($0)" } ?? "")"
        case .remove(let account): "remove \(shellWord(account))"
        case .move(let account, let place): "move \(shellWord(account)) \(place)"
        case .defaultLimit(let percent): "limit\(number("--default", percent))"
        case .limit(let account, let limit, let week):
            "limit \(shellWord(account))\(limit.map { " \(number("", $0.usual).trimmingCharacters(in: .whitespaces))\(number("--last-day", $0.lastDay))\(number("--last-hour", $0.lastHour))" } ?? " --none")\(week ? " --this-week" : "")"
        case .skip(let account): "skip \(shellWord(account))"
        case .remind(let account, let reminder):
            "remind \(shellWord(account))\(reminder.map { $0.at.map { number("", $0).replacingOccurrences(of: "  ", with: " ") }.joined() + ($0.beforeReset ? " --before-reset" : "") } ?? " --none")"
        case .undo: "undo"
        case .pause: "pause"
        case .resume: "resume"
        case .stop: "stop"
        }
        return "queue \(words)"
    }

    /// Something that can be said about the numbers alone.
    var wrongNumber: String? {
        if case .limit(_, let limit?, _) = self { return limit.wrong }
        if case .remind(_, let reminder?) = self { return reminder.wrong }
        if case .defaultLimit(let percent) = self, !SwitchAtOptions.accepts(percent) { return "the default limit must be \(SwitchAtOptions.accepted) for the limit itself" }
        return nil
    }
}

struct QueueRefusal: Error, Equatable { let text: String }

struct ChangedQueue {
    /// nil after `stop`.
    var queue: Queue?
    var limits: [AccountLimits.Entry]
    var notes: [String] = []
    /// The change with the identities of the accounts that it named.
    let change: QueueChange
}

extension Queue {
    /// The queue after the change. `accounts` is empty when cswap could not be read. `shown` are the names that the user knows.
    /// `recent` are the switches of the last hour, also those of an earlier queue, and `lastSwitch` is the last line of the history.
    static func changing(_ queue: Queue?, _ change: QueueChange, _ accounts: [Account], shown: AccountNames? = nil, recent: [Date] = [], lastSwitch: SwitchRecord? = nil,
                         limits: AccountLimits = AccountLimits(), _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        func only(_ changed: Result<Queue?, QueueRefusal>, _ limits: [AccountLimits.Entry]) -> Result<ChangedQueue, QueueRefusal> {
            changed.map { ChangedQueue(queue: $0, limits: limits, change: change) }
        }
        let changed: Result<ChangedQueue, QueueRefusal> = if let wrong = change.wrongNumber {
            .failure(QueueRefusal(text: wrong))
        } else {
            switch change {
            case .limit(let account, let limit, let week): limiting(queue, account, limit, week: week, accounts, shown, limits.accounts, now)
            case .skip(let account): skipping(queue, account, accounts, shown, limits.accounts, now)
            case .remind(let account, let reminder): reminding(queue, account, reminder, accounts, shown, limits.accounts, now)
            case .undo where queue?.isSingleSwitch == true && queue?.state != .ended: .failure(QueueRefusal(text: waitingSwitch))
            case .undo: limits.last.map { last in
                    let areBack = last.accounts.current(accounts, queue, now) == limits.accounts.current(accounts, queue, now)
                    return only(undoing(last, now: queue, areBack: areBack, accounts, recent: recent, lastSwitch: lastSwitch, now), last.accounts)
                } ?? .failure(QueueRefusal(text: "there is no change to take back"))
            default: changed(queue, change, accounts, shown, recent, now).map { var new = $0; new.limits = limits.accounts; return new }
            }
        }
        return changed.map {
            var new = $0
            new.queue?.edition = UUID()
            new.queue?.limits = new.limits
            new.queue?.tellAgain(after: queue, now)
            return new
        }
    }

    /// What was told about the percentage from before says nothing about another one. And what has passed already is no news
    /// for the user who changes a reminder now, or takes such a change back.
    private mutating func tellAgain(after before: Queue?, _ now: Date) {
        guard let before else { return }
        for index in accounts.indices {
            guard let old = before.index(of: accounts[index].id).map({ before.accounts[$0] }) else { continue }
            let percent = leave(accounts[index], now).percent, earlier = before.leave(old, now).percent
            if percent != earlier { accounts[index].toldAt = nil }
            if limits.of(old.id)?.reminder != before.limits.of(old.id)?.reminder { accounts[index].passOver(now) }
        }
    }

    private static func limiting(_ queue: Queue?, _ text: String, _ limit: AccountLimit?, week: Bool, _ accounts: [Account], _ shown: AccountNames?,
                                 _ limits: [AccountLimits.Entry], _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        func no(_ text: String) -> Result<ChangedQueue, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        let id: AccountID, names = AccountNames(accounts)
        switch names.find(text, as: "the account", shown: shown) {
        case .failure(let error):
            // cswap can have lost it since.
            guard limit == nil, case .failure(.unknown) = names.find(text) else { return no(error.message) }
            let found = limits.current(accounts, queue, now).named(text)
            guard let old = found.first else { return no(error.message) }
            guard found.count == 1 else { return no("the account \(text) fits more than one that cswap does not list any more; name it as it is written here: \(found.map { shellWord(limits.lostName($0)) }.joined(separator: ", "))") }
            id = old.account
        case .success(let found): id = found
        }
        let name = names.name(id), known = accounts.one(id)?.weeklyReset(now)
        // The queue can expect a reset that cswap does not report yet. One that has ended expects nothing.
        let reset = known ?? undoable(queue)?.reset(of: id)
        var entry = limits.of(id)?.current(reset, now) ?? AccountLimits.Entry(account: id)
        entry.name = name
        if week {
            guard limit != nil || entry.week != nil || entry.isSkipped else { return no("\(name) has no limit for this week, and it is not skipped") }
            guard limit == nil || known != nil else { return no("\(notKnown(name)), so a limit for this week is not possible; set one for good") }
            // Without one, the skip ends too. With one it stays: the limit is for when the user names the account.
            if limit == nil { entry.isSkipped = false }
            (entry.week, entry.until) = (limit, limit.flatMap { _ in known })
        } else {
            guard limit != nil || entry.always != nil else { return no("\(name) has no limit of its own") }
            entry.always = limit
        }
        return .success(ChangedQueue(queue: queue, limits: limits.replacing(id, with: entry.current(reset, now)), change: .limit(id.stored, limit, week: week)))
    }

    /// cswap reports no reset before an account is used again after the last one.
    private static func notKnown(_ name: String) -> String { "cswap does not say when the week of \(name) ends" }

    private static func skipping(_ queue: Queue?, _ text: String, _ accounts: [Account], _ shown: AccountNames?, _ limits: [AccountLimits.Entry], _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        func no(_ text: String) -> Result<ChangedQueue, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        guard let queue, queue.state != .ended else { return no("there is no queue; set one first with `queue set`") }
        guard !queue.isSingleSwitch else { return no(waitingSwitch) }
        let id: AccountID, names = AccountNames(accounts)
        switch names.find(text, as: "the account", shown: shown) {
        case .failure(let error): return no(error.message)
        case .success(let found): id = found
        }
        let name = names.name(id)
        guard let index = queue.index(of: id) else { return no("\(name) is not in the queue") }
        guard !queue.isInUse(queue.accounts[index]) else { return no("\(name) is in use; switch to another account first") }
        guard let reset = accounts.one(id)?.weeklyReset(now) else { return no("\(notKnown(name)), so it cannot be skipped until then") }
        var entry = limits.of(id)?.current(reset, now) ?? AccountLimits.Entry(account: id)
        if entry.isSkipped { return .success(ChangedQueue(queue: queue, limits: limits, notes: ["It is skipped already."], change: .skip(id.stored))) }
        (entry.name, entry.isSkipped, entry.until) = (name, true, reset)
        return .success(ChangedQueue(queue: queue, limits: limits.replacing(id, with: entry), change: .skip(id.stored)))
    }

    private static func reminding(_ queue: Queue?, _ text: String, _ reminder: AccountReminder?, _ accounts: [Account], _ shown: AccountNames?, _ limits: [AccountLimits.Entry], _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        func no(_ text: String) -> Result<ChangedQueue, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        let id: AccountID, names = AccountNames(accounts)
        switch names.find(text, as: "the account", shown: shown) {
        case .failure(let error): return no(error.message)
        case .success(let found): id = found
        }
        let name = names.name(id), reset = accounts.one(id)?.weeklyReset(now) ?? undoable(queue)?.reset(of: id)
        var entry = limits.of(id)?.current(reset, now) ?? AccountLimits.Entry(account: id)
        guard reminder != nil || entry.reminder != nil else { return no("\(name) has no reminder") }
        (entry.name, entry.reminder) = (name, reminder)
        var notes: [String] = []
        if let queue = undoable(queue), let highest = reminder?.at.max() {
            let limit = (entry.week ?? entry.always)?.usual ?? queue.rules.leaveAt
            if highest >= limit, limit < LeaveRule.limit { notes.append("A reminder at \(QueueText.percent(limit)) or more comes only while the limit of \(name) is higher, because the queue leaves it at \(QueueText.percent(limit)).") }
        }
        return .success(ChangedQueue(queue: queue, limits: limits.replacing(id, with: entry.current(reset, now)), notes: notes, change: .remind(id.stored, reminder)))
    }

    private static func changed(_ queue: Queue?, _ change: QueueChange, _ accounts: [Account], _ shown: AccountNames?, _ recent: [Date], _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        func no(_ text: String) -> Result<ChangedQueue, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        if case .set(let named, let once) = change { return setting(queue, named, once: once, accounts, shown, recent, now) }
        guard var next = queue, next.state != .ended || change == .stop else { return no("there is no queue; set one first with `queue set`") }
        if change == .stop { return .success(ChangedQueue(limits: [], change: change)) }
        guard !next.isSingleSwitch else { return no(waitingSwitch) }

        /// In the queue, by what was read last, so that it also works without cswap.
        func place(of text: String) -> Result<Int, QueueRefusal> {
            switch next.names.find(text, shown: shown) {
            case .failure(.unclear(let why)): .failure(QueueRefusal(text: "\(text) \(why)"))
            // An account that cswap has not listed since the queue was stored.
            case .failure(.unknown): next.index(of: AccountID(email: text)).map { .success($0) } ?? .failure(QueueRefusal(text: "\(text) is not in the queue"))
            case .success(let id): next.index(of: id).map { .success($0) } ?? .failure(QueueRefusal(text: "\(next.name(id)) is not in the queue"))
            }
        }
        var notes: [String] = [], identified = change
        switch change {
        case .set, .stop, .limit, .skip, .remind, .undo: break
        case .add(let text, let place):
            let id: AccountID
            switch AccountNames(accounts).find(text, as: "the account", shown: shown) {
            case .failure(let error): return no(error.message)
            case .success(let found): id = found
            }
            guard next.index(of: id) == nil else { return no("\(next.name(id)) is in the queue already") }
            let entry = Entry(id, accounts, now)
            guard (1...next.accounts.count + 1).contains(place ?? 1) else { return no("the place must be from 1 to \(next.accounts.count + 1)") }
            next.newOrder = nil
            next.accounts.insert(entry, at: place.map { $0 - 1 } ?? Self.place(of: entry, in: next.accounts))
            identified = .add(id.stored, place: place)
            notes += next.togetherNotes(with: id)
        case .remove(let text):
            let index: Int
            switch place(of: text) {
            case .failure(let refusal): return .failure(refusal)
            case .success(let found): index = found
            }
            let id = next.accounts[index].id
            guard !next.isInUse(next.accounts[index]) else { return no("\(next.name(id)) is in use; switch to another account first") }
            guard next.accounts.count > 2 else { return no("a queue needs two accounts; `queue stop` ends it") }
            next.accounts.remove(at: index)
            next.newOrder = nil
            identified = .remove(id.stored)
        case .move(let text, let new):
            let index: Int
            switch place(of: text) {
            case .failure(let refusal): return .failure(refusal)
            case .success(let found): index = found
            }
            guard (1...next.accounts.count).contains(new) else { return no("the place must be from 1 to \(next.accounts.count)") }
            identified = .move(next.accounts[index].id.stored, place: new)
            next.accounts.insert(next.accounts.remove(at: index), at: new - 1)
            next.newOrder = nil
        case .defaultLimit(let percent): next.rules.leaveAt = percent
        case .pause:
            guard next.state == .running else { return .success(ChangedQueue(queue: next, limits: [], notes: ["It is paused already."], change: change)) }
            next.state = .paused
            next.stopped = Notice(at: now, text: "the user paused it", told: true)
        case .resume:
            guard next.state == .paused else { return .success(ChangedQueue(queue: next, limits: [], notes: ["It is running already."], change: change)) }
            if let why = next.cannotGoOn(accounts) { return no(why) }
            next.state = .running
            next.stopped = nil
            notes.append(QueueText.goesOn(next))
        }
        return .success(ChangedQueue(queue: next, limits: [], notes: notes, change: identified))
    }

    static let waitingSwitch = "a switch from `switch-at` is waiting; end it with `switch-at --cancel` first"

    private static func setting(_ old: Queue?, _ named: [String], once: Bool, _ accounts: [Account], _ shown: AccountNames?, _ recent: [Date], _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        func no(_ text: String) -> Result<ChangedQueue, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        let running = old.flatMap { $0.state == .ended ? nil : $0 }
        if running?.isSingleSwitch == true { return no(waitingSwitch) }
        if once, running != nil { return no("there is a queue already, and only one is possible; end it with `queue stop` first") }
        guard named.count > 1 else { return no("a queue needs two or more accounts") }
        let names = AccountNames(accounts)
        var ids: [AccountID] = []
        for text in named {
            switch names.find(text, as: "the account", shown: shown) {
            case .failure(let error): return no(error.message)
            case .success(let id): ids.append(id)
            }
        }
        guard Set(ids).count == ids.count else { return no("an account is named twice") }
        guard let active = accounts.active?.id else { return no("cswap reports no active account, so the queue cannot start") }
        guard ids.contains(active) else { return no("\(names.name(active)) is in use and must be in the queue") }

        var next = running ?? Queue(ids, inUse: active, now: now)
        // An entry without its organization fits two accounts when it was not taken over, so it starts anew.
        next.accounts = ids.map { id in running?.accounts.first { $0.id == id || id.organization == nil && $0.id.isSame(as: id) } ?? Entry(id, accounts, now) }
        if next.inUse.organization == nil { next.inUse = active }
        next.isUnclear = nil
        next.listed = names.all
        next.readAt = now
        next.seenAt = now
        next.newOrder = nil
        if running == nil {
            next.once = once
            // The switches before count too: they are what gets accounts flagged.
            next.switches = Set((old?.switches ?? []) + recent).sorted()
        }
        var notes = next.togetherNotes()
        if next.state == .paused { notes.append("The queue is still paused; to go on, \(QueueText.howTo("resume", "`queue resume`", next)).") } else { notes.append(QueueText.goesOn(next)) }
        return .success(ChangedQueue(queue: next, limits: [], notes: notes, change: .set(ids.map(\.stored), once: once)))
    }

    private func togetherNotes(with id: AccountID? = nil) -> [String] {
        together.filter { pair in id.map { pair.0 == $0 || pair.1 == $0 } ?? true }
            .map { "\(name($0.0)) and \(name($0.1)) reset at about the same time: ask the user which one comes first." }
    }
}

extension Queue.Entry {
    init(_ id: AccountID, _ accounts: [Account], _ now: Date) {
        self.init(id)
        let account = accounts.one(id)
        read(account, now)
        resetsAt = account?.weeklyReset(now)
        // The user sees its use when it comes into the queue. So stopping and setting a queue tells nothing twice.
        passOver(now)
    }

    /// Only what it reaches from now on is told.
    mutating func passOver(_ now: Date) { (askedAt, asked) = (used7d ?? askedAt, Set(passedPoints(now))) }
}
