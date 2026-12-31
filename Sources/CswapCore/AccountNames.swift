import Foundation

/// Which account is meant. Two accounts can have one email address, and a number can change, so neither is enough.
///
/// It is stored as one string: `a@example.com`, `a@example.com <organizationUuid>`, or `a@example.com -` for the
/// personal account, which has an empty one. So files from before it are read as they are.
public struct AccountID: Codable, Hashable, Sendable {
    let email: String
    /// nil when it is not known: from an older cswap, or from a file that was written before it was stored.
    let organization: String?

    init(email: String, organization: String? = nil) {
        self.email = email
        self.organization = organization
    }

    init(stored: String) {
        let parts = stored.split(separator: " ", maxSplits: 1).map(String.init)
        self.init(email: parts.first ?? stored, organization: parts.count < 2 ? nil : parts[1] == "-" ? "" : parts[1])
    }

    var stored: String { organization.map { "\(email) \($0.isEmpty ? "-" : $0)" } ?? email }

    public init(from decoder: Decoder) throws { self.init(stored: try decoder.singleValueContainer().decode(String.self)) }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(stored)
    }

    /// Whether both can mean the same account. Without the organization of one of them, the email address decides.
    func isSame(as other: AccountID) -> Bool {
        email == other.email && (organization == nil || other.organization == nil || organization == other.organization)
    }
}

extension Account {
    var id: AccountID { AccountID(email: email, organization: organizationUuid) }
}

extension [Account] {
    var active: Account? { first { $0.active == true } }

    /// More than one only when cswap lists an account twice, or when the organization is not known.
    func matching(_ id: AccountID) -> [Account] {
        let exact = filter { $0.id == id }
        return exact.isEmpty ? filter { $0.id.isSame(as: id) } : exact
    }

    /// nil when it is missing, and also when it is not known which one is meant.
    func one(_ id: AccountID) -> Account? {
        let found = matching(id)
        return found.count == 1 ? found[0] : nil
    }

    /// Whether this account, and no other one, is certainly in use. A row without an organization can be another account
    /// with the same email address, so it does not count for one whose organization is known.
    func uses(_ id: AccountID) -> Bool {
        guard let account = one(id), account.active == true else { return false }
        return id.organization == nil || account.organizationUuid != nil
    }
}

/// What a name is made of. The queue keeps it, so that it can name its accounts without cswap.
struct ListedAccount: Codable, Equatable, Sendable {
    let id: AccountID
    /// nil once cswap does not list the account any more.
    var number: Int?
    let plan: String?
    let alias: String?
    /// The weekly reset at the last look, also of an account that is not in the queue: it says whether a limit for one week has ended.
    let resetsAt: Date?

    init(_ account: Account) {
        id = account.id
        number = account.number
        plan = account.plan?.label.flatMap { $0.isEmpty ? nil : $0 }
        alias = account.alias
        resetsAt = account.lastReset
    }
}

/// How accounts are shown, and which one a typed name means.
struct AccountNames: Equatable {
    let all: [ListedAccount]

    init(_ all: [ListedAccount]) { self.all = all }
    init(_ accounts: [Account]) { all = accounts.map(ListedAccount.init) }

    func listed(_ id: AccountID) -> ListedAccount? { all.first { $0.id == id } ?? all.first { $0.id.isSame(as: id) } }

    /// The email address, and what tells the account from another one with that address.
    func name(_ id: AccountID) -> String {
        let same = all.filter { $0.id.email == id.email }
        guard same.contains(where: { !$0.id.isSame(as: id) }) else { return id.email }
        let own = listed(id)
        if let plan = own?.plan, same.filter({ $0.plan == plan }).count == 1 { return "\(id.email) (\(plan))" }
        return "\(id.email) (\(own?.number.map { "account \($0)" } ?? "no longer in cswap"))"
    }

    enum Miss: Error, Equatable {
        case unknown
        /// The end of a sentence that begins with the name.
        case unclear(String)
    }

    /// `text` is a number of cswap, an alias, an email address, or a name from `name`. An alias cannot be taken for one of
    /// the others: cswap allows no "@" in it, and not only digits.
    func find(_ text: String) -> Result<AccountID, Miss> {
        let ways: [(ListedAccount) -> Bool] = [
            { $0.number.map(String.init) == text }, { $0.alias.map { $0.lowercased() == text.lowercased() } ?? false },
            { $0.id.email == text }, { name($0.id) == text },
        ]
        let found = ways.lazy.map { all.filter($0) }.first { !$0.isEmpty } ?? []
        guard let first = found.first else { return .failure(.unknown) }
        if found.contains(where: { $0.id != first.id }) {
            let each = found.map { "\($0.number.map(String.init) ?? "no longer in cswap") (\($0.plan ?? "plan unknown"))" }
            return .failure(.unclear("fits more than one account: \(each.joined(separator: ", ")); name it by its number"))
        }
        let twice = all.filter { $0.id == first.id }
        guard twice.count == 1 else {
            return .failure(.unclear("is listed more than once in cswap (\(twice.compactMap(\.number).map(String.init).joined(separator: ", "))), so it is not known which one is meant"))
        }
        return .success(first.id)
    }

    /// The same for a name that the user has from `shown`, the names of the last look. That is what they mean.
    func find(_ text: String, shown: AccountNames?) -> Result<AccountID, Miss> {
        let found = find(text)
        guard case .success(let meant)? = shown?.find(text) else { return found }
        guard case .success(let now) = found else { return all.contains { $0.id == meant } ? .success(meant) : found }
        guard !now.isSame(as: meant) else { return found }
        return .failure(.unclear("was \(shown?.name(meant) ?? meant.email) and is \(name(now)) now, because the numbers have changed; look at them again with `queue show`"))
    }

    /// `label` says what was named, for the error.
    func find(_ text: String, as label: String, shown: AccountNames? = nil) -> Result<AccountID, SwitchAtArgumentError> {
        find(text, shown: shown).mapError {
            switch $0 {
            case .unknown: SwitchAtArgumentError(message: "\(label) \(text) is not in `cswap list`")
            case .unclear(let why): SwitchAtArgumentError(message: "\(label) \(text) \(why)")
            }
        }
    }
}

/// `text` as one word of a shell command.
func shellWord(_ text: String) -> String {
    let plain = CharacterSet(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789@._+-/")
    guard text.isEmpty || !text.unicodeScalars.allSatisfy(plain.contains) else { return text }
    return "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
}
