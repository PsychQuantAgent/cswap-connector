import Foundation

/// An account with a small plan is soon used up, and every switch makes each open session send its whole conversation again.
/// So cswap's choice of one is passed on only when there is a reason against every account with a larger plan.
struct AccountChoice: Equatable {
    /// The labels of cswap. A plan that is not one of these, or not known, is not small. cswap has one label for every seat of a team.
    static let small: Set<String> = ["Pro", "Team", "Free"]

    let target: AccountRef
    /// It is not the one that cswap would take.
    let isOther: Bool
    /// What has to be said about the plan, or nil.
    let note: String?

    private init(_ target: AccountRef, isOther: Bool = false, note: String? = nil) { (self.target, self.isOther, self.note) = (target, isOther, note) }

    /// What the user has set: for single accounts, and for the queue that is there.
    struct Settings { let limits: [AccountLimits.Entry], rules: Queue.Rules }

    private static let unread = "The plans of the accounts were not compared, because cswap could not be read in time, so this can be an account with a small plan."

    /// `accounts` is empty and `settings` are nil when they cannot be read: then nothing is chosen in place of cswap.
    static func between(_ cswaps: AccountRef, and accounts: [Account], _ settings: Settings?, _ now: Date) -> AccountChoice {
        guard !accounts.isEmpty else { return AccountChoice(cswaps, note: unread) }
        guard let settings, let active = accounts.active, let account = accounts.first(where: { $0.number == cswaps.number && $0.email == cswaps.email }),
              let plan = account.plan?.label, small.contains(plan) else { return AccountChoice(cswaps) }
        let alreadyFull = Set(account.fullModels(now).map(\.name))
        let larger = accounts.filter { $0.number != active.number && $0.plan?.label.map { !$0.isEmpty && !small.contains($0) } ?? false }
        // As if they were in a queue, which knows when an account can be used, and what the user has set for it.
        var asked = Queue(larger.map(\.id), inUse: active.id, now: now)
        (asked.limits, asked.rules) = (settings.limits, settings.rules)
        let each = larger.map { account -> (account: Account, entry: Queue.Entry, against: String?) in
            let entry = Queue.Entry(account.id, accounts, now)
            let against = account.active == true ? "marked as in use too" : account.isDisabled ? "disabled in cswap"
                : accounts.one(account.id) == nil ? "its address fits more than one account"
                : asked.obstacle(of: entry, now) ?? account.fullModel(now, butNot: alreadyFull)
            return (account, entry, against)
        }
        guard let best = each.filter({ $0.against == nil }).min(by: { ($0.entry.resetsAt ?? .distantFuture, $0.account.number) < ($1.entry.resetsAt ?? .distantFuture, $1.account.number) })?.account else {
            let reasons = each.map { "account \($0.account.number) (\($0.account.email)): \($0.against ?? "")" }.joined(separator: "; ")
            return AccountChoice(cswaps, note: "Its plan is small (\(plan)). " + (reasons.isEmpty ? "There is no other account with a larger plan." : "The ones with a larger plan are not proposed: \(reasons)."))
        }
        return AccountChoice(AccountRef(number: best.number, email: best.email), isOther: true,
                             note: "cswap itself would take account \(cswaps.number) (\(cswaps.email)), which has a small plan (\(plan)); account \(best.number) has a larger one (\(best.plan?.label ?? "")).")
    }

    func text(trigger: String) -> String { ProposalText.render(target, trigger: trigger, by: isOther ? "cswap-connector" : "cswap", note: note) }
}

private extension Account {
    func fullModels(_ now: Date) -> [UsageWindow] {
        usage?.scoped?.filter { ($0.pct ?? 0) >= LeaveRule.full && ($0.resetsAt.flatMap(AccountsBlock.parseDate) ?? .distantFuture) > now } ?? []
    }

    /// "Fable at 100%": a session of that model would stop again at once. The queue does not look at these windows.
    /// It is no reason when the account with the small plan has used up the same one.
    func fullModel(_ now: Date, butNot others: Set<String?>) -> String? {
        fullModels(now).first { !others.contains($0.name) }.map { "\($0.name.flatMap { $0.isEmpty ? nil : $0 } ?? "one model") at \(AccountsBlock.formatPercent($0.pct ?? 0))" }
    }
}
