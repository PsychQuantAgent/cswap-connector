import Foundation

/// The login that cswap has stored for an account, when the user has to do something about it. Only the user can sign in.
enum Login: Equatable, Sendable {
    case expired
    /// Only a guide: cswap does not know of a login that was ended before its time.
    case ends(Date)

    static let soon: TimeInterval = 3 * 86400
    static let needed = "it has to be signed in again"

    /// What a list of cswap says. `token_expired` is no reason: cswap tries again by itself.
    init?(_ account: Account?, _ now: Date) {
        guard let account else { return nil }
        if account.usageStatus == "relogin_required" { self = .expired; return }
        // When the date has passed and cswap can still read the usage, the login works.
        guard case .string(let text)? = account.loginExpiresAt, let end = AccountsBlock.parseDate(text), end > now, end <= now + Self.soon else { return nil }
        self = .ends(end)
    }
}

private extension Queue.Entry {
    /// An account that the user has disabled in cswap is not reminded of.
    func toRemind(_ now: Date) -> Login? {
        guard isDisabled != true, known != false else { return nil }
        return needsLogin == true ? .expired : loginEndsAt.flatMap { $0 > now ? .ends($0) : nil }
    }
}

extension Queue {
    /// How long after a reminder the next one comes: for the account that would be next, and for the others.
    static let remindsEvery: (next: TimeInterval, later: TimeInterval) = (12 * 3600, 86400)

    /// The accounts that wait for a login or soon will, in the order of the queue.
    private func loginsToRemind(_ now: Date) -> [(entry: Entry, login: Login)] {
        accounts.filter { !isInUse($0) }.compactMap { entry in entry.toRemind(now).map { (entry, $0) } }
    }

    /// Whether this is the account that would be next if it were signed in.
    private func wouldBeNext(_ entry: Entry, _ now: Date) -> Bool {
        accounts.first { !isInUse($0) && ($0.toRemind(now) == .expired && skippedUntil($0, now) == nil || obstacle(of: $0, now) == nil) }?.id == entry.id
    }

    /// When no account needs a login any more, the next case is told at once.
    mutating func forgetReminder(_ now: Date) { if loginsToRemind(now).isEmpty { loginToldAt = nil } }

    /// One line for all accounts that need a login, until the login is there. It switches nothing.
    mutating func remindOfLogins(_ now: Date) -> String? {
        guard state == .running, !isSingleSwitch else { return nil }
        let logins = loginsToRemind(now)
        guard !logins.isEmpty else { return nil }
        let wait = logins.contains { wouldBeNext($0.entry, now) } ? Self.remindsEvery.next : Self.remindsEvery.later
        guard loginToldAt.map({ now >= $0 + wait }) ?? true else { return nil }
        loginToldAt = now
        return QueueText.logins(self, logins, now)
    }
}

extension QueueText {
    /// What the user runs. Not in Claude Code: it prints a link and waits for a code.
    static func signIn(_ id: AccountID, _ queue: Queue) -> String { "`cswap login \(queue.names.listed(id)?.number.map(String.init) ?? "<number>")`" }

    static let inTerminal = "in a terminal of its own. The account in use stays"

    fileprivate static func logins(_ queue: Queue, _ logins: [(entry: Queue.Entry, login: Login)], _ now: Date) -> String {
        let each = logins.map { entry, login in
            switch login {
            case .expired: "\(queue.name(entry.id)) has to be signed in again before its turn (\(signIn(entry.id, queue)))"
            case .ends(let end): "the login of \(queue.name(entry.id)) ends \(time(end, now: now)) (\(signIn(entry.id, queue)))"
            }
        }
        return "\(each.joined(separator: ", ")). Run \(logins.count == 1 ? "it" : "each") \(inTerminal)."
    }

    /// With a question about going to an account whose login ends soon, or "".
    static func loginEnds(_ entry: Queue.Entry, _ queue: Queue, _ now: Date) -> String {
        guard let end = entry.loginEndsAt, end > now else { return "" }
        return " Its login ends \(time(end, now: now)): \(signIn(entry.id, queue)) renews it, \(inTerminal)."
    }
}
