import Foundation

/// One change that the user asked for. The command and the MCP tool both make one of these, so every check exists once.
public enum QueueChange: Equatable, Sendable {
    case set([String], once: Bool)
    /// Places count from 1. Without one, the reset gives it.
    case add(String, place: Int?)
    case remove(String)
    case move(String, place: Int)
    case rules(askAt: Double?, leaveAt: Double?, goOn: Bool?)
    case pause, resume, stop

    static let asks = 40.0...99.0

    /// These need the usage and the resets; the others work without cswap.
    var needsAccounts: Bool {
        switch self {
        case .set, .add, .resume: true
        default: false
        }
    }

    /// The command that does the same.
    var command: String {
        func number(_ name: String, _ value: Double?) -> String { value.map { " \(name) \($0 == $0.rounded() ? String(Int($0)) : String($0))" } ?? "" }
        let words = switch self {
        case .set(let accounts, let once): "set \(accounts.map(shellWord).joined(separator: " "))\(once ? " --once" : "")"
        case .add(let account, let place): "add \(shellWord(account))\(place.map { " --at \($0)" } ?? "")"
        case .remove(let account): "remove \(shellWord(account))"
        case .move(let account, let place): "move \(shellWord(account)) \(place)"
        case .rules(let askAt, let leaveAt, let goOn): "rules\(number("--ask-at", askAt))\(goOn.map { $0 ? " --go-on" : " --wait" } ?? "")\(number("--leave-at", leaveAt))"
        case .pause: "pause"
        case .resume: "resume"
        case .stop: "stop"
        }
        return "queue \(words)"
    }

    /// Something only `rules` can say about its own numbers.
    var wrongNumber: String? {
        guard case .rules(let askAt, let leaveAt, let goOn) = self else { return nil }
        if askAt == nil, leaveAt == nil, goOn == nil { return "name at least one rule to change" }
        if let askAt, !Self.asks.contains(askAt) { return "the percentage to ask at must be from 40 to 99" }
        if let leaveAt, !SwitchAtOptions.accepts(leaveAt) { return "the percentage to leave at must be \(SwitchAtOptions.accepted) for the limit itself" }
        return nil
    }
}

struct QueueRefusal: Error, Equatable { let text: String }

struct ChangedQueue {
    /// nil after `stop`.
    var queue: Queue?
    var notes: [String] = []
    /// The change with the identities of the accounts that it named.
    let change: QueueChange
}

extension Queue {
    /// The queue after the change. `accounts` is empty when cswap could not be read. `shown` are the names that the user knows.
    /// `recent` are the switches of the last hour, also those of an earlier queue.
    static func changing(_ queue: Queue?, _ change: QueueChange, _ accounts: [Account], shown: AccountNames? = nil, recent: [Date] = [],
                         _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        let changed = change.wrongNumber.map { .failure(QueueRefusal(text: $0)) } ?? changed(queue, change, accounts, shown, recent, now)
        return changed.map { var new = $0; new.queue?.edition = UUID(); return new }
    }

    private static func changed(_ queue: Queue?, _ change: QueueChange, _ accounts: [Account], _ shown: AccountNames?, _ recent: [Date], _ now: Date) -> Result<ChangedQueue, QueueRefusal> {
        func no(_ text: String) -> Result<ChangedQueue, QueueRefusal> { .failure(QueueRefusal(text: text)) }
        if case .set(let named, let once) = change { return setting(queue, named, once: once, accounts, shown, recent, now) }
        guard var next = queue, next.state != .ended || change == .stop else { return no("there is no queue; set one first with `queue set`") }
        if change == .stop { return .success(ChangedQueue(change: change)) }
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
        case .set, .stop: break
        case .add(let text, let place):
            let id: AccountID
            switch AccountNames(accounts).find(text, as: "the account", shown: shown) {
            case .failure(let error): return no(error.message)
            case .success(let found): id = found
            }
            guard next.index(of: id) == nil else { return no("\(next.name(id)) is in the queue already") }
            let entry = Entry(id, accounts, now)
            guard (1...next.accounts.count + 1).contains(place ?? 1) else { return no("the place must be from 1 to \(next.accounts.count + 1)") }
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
            if next.question?.to == id { next.question = nil }
            identified = .remove(id.stored)
        case .move(let text, let new):
            let index: Int
            switch place(of: text) {
            case .failure(let refusal): return .failure(refusal)
            case .success(let found): index = found
            }
            guard next.accounts.indices.contains(new - 1) else { return no("the place must be from 1 to \(next.accounts.count)") }
            identified = .move(next.accounts[index].id.stored, place: new)
            next.accounts.insert(next.accounts.remove(at: index), at: new - 1)
        case .rules(let askAt, let leaveAt, let goOn):
            next.setRules(askAt: askAt, leaveAt: leaveAt, goOn: goOn)
            if goOn == true { notes.append(QueueText.goesOn) }
        case .pause:
            guard next.state == .running else { return .success(ChangedQueue(queue: next, notes: ["It is paused already."], change: change)) }
            next.state = .paused
            next.stopped = Notice(at: now, text: "the user paused it", told: true)
            next.question = nil
        case .resume:
            guard next.state == .paused else { return .success(ChangedQueue(queue: next, notes: ["It is running already."], change: change)) }
            guard next.isUnclear != true else { return no("the queue does not know which accounts are meant, so set the order again with their numbers: `queue set <number> <number> …`") }
            guard accounts.active != nil else { return no("cswap reports no active account, so the queue cannot go on") }
            let name = next.name(next.inUse)
            guard next.current != nil else { return no("\(name) is in use and is not in the queue; add it with `queue add \(shellWord(name))`, or switch with cswap to an account of the queue") }
            next.state = .running
            next.stopped = nil
            // The user knows about the many switches; only the wait of 3 minutes goes on.
            next.switches = Array(next.switches.suffix(1))
        }
        return .success(ChangedQueue(queue: next, notes: notes, change: identified))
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
        next.newOrder = nil
        if running == nil {
            next.once = once
            // The switches before count too: they are what gets accounts flagged.
            next.switches = Set((old?.switches ?? []) + recent).sorted()
        }
        if let to = next.question?.to, next.index(of: to) == nil { next.question = nil }
        var notes = next.togetherNotes()
        if next.state == .paused { notes.append("The queue is still paused; `queue resume` goes on.") }
        return .success(ChangedQueue(queue: next, notes: notes, change: .set(ids.map(\.stored), once: once)))
    }

    private mutating func setRules(askAt: Double?, leaveAt: Double?, goOn: Bool?) {
        if let askAt {
            // Below the new percentage, it has not been asked for that one.
            for index in accounts.indices where (accounts[index].used7d ?? 0) < askAt { accounts[index].asked.remove(Point.first) }
            rules.askAt = askAt
        }
        if let leaveAt { rules.leaveAt = leaveAt }
        if let goOn { rules.goOnWithoutAnswer = goOn }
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
    }
}
