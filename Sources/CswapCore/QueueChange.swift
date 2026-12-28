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
        guard case .rules(let askAt, let leaveAt, let goOn) = self else { return "queue" }
        func number(_ name: String, _ value: Double?) -> [String] { value.map { [name, $0 == $0.rounded() ? String(Int($0)) : String($0)] } ?? [] }
        return (["queue rules"] + number("--ask-at", askAt) + (goOn.map { [$0 ? "--go-on" : "--wait"] } ?? []) + number("--leave-at", leaveAt)).joined(separator: " ")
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

extension Queue {
    /// The queue after the change, or nil after `stop`. `accounts` is empty when cswap could not be read.
    static func changing(_ queue: Queue?, _ change: QueueChange, _ accounts: [Account], _ now: Date) -> Result<(queue: Queue?, notes: [String]), QueueRefusal> {
        func no(_ text: String) -> Result<(queue: Queue?, notes: [String]), QueueRefusal> { .failure(QueueRefusal(text: text)) }
        if let wrong = change.wrongNumber { return no(wrong) }
        if case .set(let emails, let once) = change { return setting(queue, emails, once: once, accounts, now) }
        guard var next = queue, next.state != .ended || change == .stop else { return no("there is no queue; set one first with `queue set`") }
        if change == .stop { return .success((nil, [])) }
        guard !next.isSingleSwitch else { return no(waitingSwitch) }

        var notes: [String] = []
        switch change {
        case .set, .stop: break
        case .add(let email, let place):
            guard next.index(of: email) == nil else { return no("\(email) is in the queue already") }
            if let error = SwitchAtOptions.check("the account", email, in: accounts) { return no(error.message) }
            let entry = Entry(email: email, accounts, now)
            guard (1...next.accounts.count + 1).contains(place ?? 1) else { return no("the place must be from 1 to \(next.accounts.count + 1)") }
            next.accounts.insert(entry, at: place.map { $0 - 1 } ?? Self.place(of: entry, in: next.accounts))
            notes += next.togetherNotes(with: email)
        case .remove(let email):
            guard let index = next.index(of: email) else { return no("\(email) is not in the queue") }
            guard email != next.inUse else { return no("\(email) is in use; switch to another account first") }
            guard next.accounts.count > 2 else { return no("a queue needs two accounts; `queue stop` ends it") }
            next.accounts.remove(at: index)
            if next.question?.to == email { next.question = nil }
        case .move(let email, let place):
            guard let index = next.index(of: email) else { return no("\(email) is not in the queue") }
            guard next.accounts.indices.contains(place - 1) else { return no("the place must be from 1 to \(next.accounts.count)") }
            next.accounts.insert(next.accounts.remove(at: index), at: place - 1)
        case .rules(let askAt, let leaveAt, let goOn):
            next.setRules(askAt: askAt, leaveAt: leaveAt, goOn: goOn)
            if goOn == true { notes.append(QueueText.goesOn) }
        case .pause:
            guard next.state == .running else { return .success((next, ["It is paused already."])) }
            next.state = .paused
            next.stopped = Notice(at: now, text: "the user paused it", told: true)
            next.question = nil
        case .resume:
            guard next.state == .paused else { return .success((next, ["It is running already."])) }
            guard accounts.contains(where: { $0.active == true }) else { return no("cswap reports no active account, so the queue cannot go on") }
            guard next.current != nil else { return no("\(next.inUse) is in use and is not in the queue; add it with `queue add \(next.inUse)`, or switch with cswap to an account of the queue") }
            next.state = .running
            next.stopped = nil
            // The user knows about the many switches; only the wait of 3 minutes goes on.
            next.switches = Array(next.switches.suffix(1))
        }
        return .success((next, notes))
    }

    static let waitingSwitch = "a switch from `switch-at` is waiting; end it with `switch-at --cancel` first"

    private static func setting(_ old: Queue?, _ emails: [String], once: Bool, _ accounts: [Account], _ now: Date) -> Result<(queue: Queue?, notes: [String]), QueueRefusal> {
        func no(_ text: String) -> Result<(queue: Queue?, notes: [String]), QueueRefusal> { .failure(QueueRefusal(text: text)) }
        let running = old.flatMap { $0.state == .ended ? nil : $0 }
        if running?.isSingleSwitch == true { return no(waitingSwitch) }
        if once, running != nil { return no("there is a queue already, and only one is possible; end it with `queue stop` first") }
        guard emails.count > 1 else { return no("a queue needs two or more accounts") }
        guard Set(emails).count == emails.count else { return no("an account is named twice") }
        for email in emails { if let error = SwitchAtOptions.check("the account", email, in: accounts) { return no(error.message) } }
        guard let active = accounts.first(where: { $0.active == true })?.email else { return no("cswap reports no active account, so the queue cannot start") }
        guard emails.contains(active) else { return no("\(active) is in use and must be in the queue") }

        var next = running ?? Queue(emails, inUse: active, now: now)
        next.accounts = emails.map { email in running?.accounts.first { $0.email == email } ?? Entry(email: email, accounts, now) }
        next.readAt = now
        next.newOrder = nil
        if running == nil {
            next.once = once
            // The switches before count too: they are what gets accounts flagged.
            next.switches = old?.switches ?? []
        }
        if let to = next.question?.to, next.index(of: to) == nil { next.question = nil }
        var notes = next.togetherNotes()
        if next.state == .paused { notes.append("The queue is still paused; `queue resume` goes on.") }
        return .success((next, notes))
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

    private func togetherNotes(with email: String? = nil) -> [String] {
        together.filter { pair in email.map { pair.0 == $0 || pair.1 == $0 } ?? true }
            .map { "\($0.0) and \($0.1) reset at about the same time: ask the user which one comes first." }
    }
}

extension Queue.Entry {
    init(email: String, _ accounts: [Account], _ now: Date) {
        self.init(email: email)
        let account = accounts.first { $0.email == email }
        read(account, now)
        resetsAt = account?.weeklyReset(now)
    }
}
