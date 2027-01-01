import Foundation

/// An account with a small plan is soon used up, and every switch makes each open session send its whole conversation again.
/// So cswap's choice of one is passed on only when no account with a larger plan can be used.
struct AccountChoice: Equatable {
    /// The labels of cswap. A plan that is not one of these, or not known, is not small. cswap has one label for every seat of a team.
    static let small: Set<String> = ["Pro", "Team", "Free"]

    let target: AccountRef
    /// It is not the one that cswap would take.
    let isOther: Bool
    /// What has to be said about the plan, or nil.
    let note: String?

    private init(_ target: AccountRef, isOther: Bool = false, note: String? = nil) { (self.target, self.isOther, self.note) = (target, isOther, note) }

    /// `limits` are those of single accounts that hold now, and nil when they cannot be read: then nothing is chosen in place of cswap.
    static func between(_ cswaps: AccountRef, and accounts: [Account], limits: [AccountLimits.Entry]?, _ now: Date) -> AccountChoice {
        guard let limits, let active = accounts.active, let account = accounts.first(where: { $0.number == cswaps.number && $0.email == cswaps.email }),
              let plan = account.plan?.label, small.contains(plan) else { return AccountChoice(cswaps) }
        let larger = accounts.filter { $0.number != active.number && !$0.isDisabled && $0.plan?.label.map { !$0.isEmpty && !small.contains($0) } ?? false }
        // As if they were in a queue, which knows when an account can be used, and what the user has set for it.
        var asked = Queue(larger.map(\.id), inUse: active.id, now: now)
        asked.limits = limits
        let free = larger.map { (account: $0, entry: Queue.Entry($0.id, accounts, now)) }.filter { asked.obstacle(of: $0.entry, now) == nil }
        guard let best = free.min(by: { ($0.entry.resetsAt ?? .distantFuture, $0.account.number) < ($1.entry.resetsAt ?? .distantFuture, $1.account.number) })?.account else {
            return AccountChoice(cswaps, note: "Its plan is small (\(plan)). No account with a larger plan can be used now.")
        }
        return AccountChoice(AccountRef(number: best.number, email: best.email), isOther: true,
                             note: "cswap itself would take account \(cswaps.number) (\(cswaps.email)), which has a small plan (\(plan)); account \(best.number) has a larger one (\(best.plan?.label ?? "")).")
    }

    func text(trigger: String) -> String { ProposalText.render(target, trigger: trigger, by: isOther ? "cswap-connector" : "cswap", note: note) }
}
