import Foundation

/// How much of its quota an account has used, as far as it can be trusted right now.
public enum UsageReading: Equatable, Sendable {
    /// The higher of the 5-hour and 7-day percentages. Per-model windows do not count.
    case known(Double)
    /// The reading is from before a window's reset; the next one will differ.
    case outdated
    case unknown(String)

    init(_ account: Account?, now: Date) {
        guard let account else { self = .unknown("not in cswap list"); return }
        if Login(account, now) == .expired { self = .unknown(Login.needed); return }
        guard account.usageStatus == "ok" else { self = .unknown(account.usageStatus ?? "no usage status"); return }
        let windows = [account.usage?.fiveHour, account.usage?.sevenDay].compactMap { $0 }.filter { $0.pct != nil }
        if windows.contains(where: { ($0.resetsAt.flatMap(AccountsBlock.parseDate) ?? .distantFuture) <= now }) {
            self = .outdated
        } else if let highest = windows.compactMap(\.pct).max() {
            self = .known(highest)
        } else {
            self = .unknown("no usage windows")
        }
    }

    var text: String {
        switch self {
        case .known(let pct): return AccountsBlock.formatPercent(pct)
        case .outdated: return "unknown (window just reset)"
        case .unknown(let reason): return "unknown (\(reason))"
        }
    }
}

/// What `switch-at` does after one successful read.
public enum SwitchDecision: Equatable, Sendable {
    public enum Stop: Equatable, Sendable {
        case untilPassed
        case activeChanged(AccountID)
        case targetUnavailable(UsageReading)
    }

    case wait
    /// The threshold is 100% and `from` shows at least 99%, but no request was stopped by the limit yet.
    case waitForLimit
    /// `from` has reached the threshold, but the usage of `to` cannot be trusted right now.
    case waitForTarget
    case switchNow
    case stop(Stop)

    static func decide(accounts: [Account], from: AccountID, to: AccountID, at rule: LeaveRule, limits: [AccountLimits.Entry] = [], errors: LimitErrors?, until: Date, now: Date) -> SwitchDecision {
        if now >= until { return .stop(.untilPassed) }
        // No active account means cswap could not tell, not that someone switched.
        guard let active = accounts.active else { return .wait }
        guard active.id.isSame(as: from) else { return .stop(.activeChanged(active.id)) }
        switch rule.state(active, errors: errors, now) {
        case .notMet: return .wait
        case .limitNotReached: return .waitForLimit
        case .met: break
        }

        let account = accounts.one(to)
        let target = UsageReading(account, now: now)
        switch target {
        case .known(let pct):
            let isAtOwnLimit = limits.reached(by: account, now) != nil
            return pct < rule.takesBelow && !isAtOwnLimit ? .switchNow : .stop(.targetUnavailable(target))
        case .outdated, .unknown: return account == nil ? .stop(.targetUnavailable(target)) : .waitForTarget
        }
    }
}

extension SwitchDecision {
    /// Why nothing was switched when the end time passed. `last` is the decision then, without the end time, or nil when cswap
    /// could not be read. `why` says what else stood in the way.
    static func overdue(_ until: Date, _ last: SwitchDecision?, from: String, to: String, at rule: LeaveRule, because why: String? = nil, needsLogin: Bool = false) -> String {
        let reached = "\(from) had reached \(rule.text)"
        let reason = switch last {
        case nil: "and cswap could not be read at the end"
        case .wait?, .waitForLimit?, .stop(.untilPassed)?: "before \(from) reached \(rule.text)"
        case .waitForTarget?: needsLogin ? "while \(to) had to be signed in again" : "while the usage of \(to) was unknown"
        case .switchNow?: "before the switch was possible, although \(reached)\(why.map { ": \($0)" } ?? "")"
        case .stop(.targetUnavailable(let target))?: "after \(reached), but \(to) is at \(target.text)"
        case .stop(.activeChanged)?: "and \(from) was not in use any more"
        }
        return "not switched: \(SwitchAt.timestamp(until)) passed \(reason)"
    }
}
