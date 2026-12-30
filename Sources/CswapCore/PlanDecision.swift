import Foundation

/// What a plan does next. A pure function of the plan, its stored progress, one reading and the time.
public enum PlanDecision: Equatable, Sendable {
    public enum Wait: Equatable, Sendable {
        case noReading
        case noActiveAccount
        /// A `cswap switch` that a crash cut off from the plan may still be running.
        case interruptedSwitch(String)
        /// The leave condition is not met, or the usage it needs is unknown.
        case staying
        /// Its limit is 100% and it shows at least 99%, but no request was stopped by the limit yet.
        case limitNotReached
        /// The leave condition is met, but every unused account is full or unreadable.
        case noneAvailable
        /// A switch failed not long ago.
        case retryingLater
    }

    case stop(PlanEnd)
    /// An earlier attempt to switch to this account has worked.
    case confirmed(String)
    case wait(Wait)
    case switchTo(String, skipping: [SkippedAccount])

    /// `accounts` is nil when the list could not be read.
    public static func decide(plan: SwitchPlan, progress: PlanProgress, accounts: [Account]?, now: Date) -> PlanDecision {
        if progress.unused.isEmpty { return .stop(.lastAccount) }
        let active = accounts?.first { $0.active == true }?.email
        // Before the deadline and before "by hand": this is the plan's own switch.
        if let active, active != progress.current, progress.attempts.contains(where: { $0.to == active && !$0.settled }) { return .confirmed(active) }
        if now >= plan.until { return .stop(.deadline) }
        guard let accounts else { return .wait(.noReading) }
        guard let active else { return .wait(.noActiveAccount) }
        guard active == progress.current else { return .stop(.switchedByHand(active)) }
        if let last = progress.attempts.last, !last.finished, now < last.startedAt + SwitchAt.switchTimeout {
            return .wait(.interruptedSwitch(last.to))
        }
        switch state(plan.leave(active), accounts.first { $0.email == active }, reset: progress.resets[active], errors: progress.limitErrors, now) {
        case .notMet: return .wait(.staying)
        case .limitNotReached: return .wait(.limitNotReached)
        case .met: break
        }

        var skipped: [SkippedAccount] = []
        for step in progress.queue(now) {
            guard let obstacle = obstacle(step, accounts, now) else {
                return progress.retry.blocks(now) ? .wait(.retryingLater) : .switchTo(step.email, skipping: skipped)
            }
            skipped.append(SkippedAccount(email: step.email, reason: obstacle))
        }
        return .wait(.noneAvailable)
    }

    static func reading(_ email: String, _ accounts: [Account], _ now: Date) -> UsageReading {
        UsageReading(accounts.first { $0.email == email }, now: now)
    }

    enum LeaveState: Equatable {
        case notMet, limitNotReached
        case met(LeaveReason)

        var isMet: Bool { if case .met = self { true } else { false } }
    }

    enum LeaveReason {
        case time, reset, usage, limit

        /// The end of a sentence with "because".
        func text(_ email: String, used: String) -> String {
            switch self {
            case .time: "the time to leave \(email) had come"
            case .reset: "the 7-day window of \(email) had reset"
            case .usage: "\(email) had used \(used)"
            case .limit: "\(email) had reached its limit"
            }
        }
    }

    /// `reset` is the stored 7-day reset of the time the account has been in use. After it, cswap reports the next one.
    /// `errors` are the limit errors logged in that time. A limit of 100% is met by one of them: the reported percentage
    /// is rounded, so an account that shows 100% can have quota left.
    static func state(_ condition: LeaveCondition, _ account: Account?, reset: Date?, errors: LimitErrors?, _ now: Date) -> LeaveState {
        if let time = condition.time, now >= time { return .met(.time) }
        if condition.leavesAtReset, let reset, now >= reset { return .met(.reset) }
        guard case .known(let used) = UsageReading(account, now: now) else { return .notMet }
        let limit = condition.limit(weeklyReset: weekly(account, now)?.reset, now: now)
        guard limit >= LeaveCondition.lastHourLimit else { return used >= limit ? .met(.usage) : .notMet }
        guard used >= LeaveCondition.standardLimit else { return .notMet }
        return errors?.stopped(account, now) == true ? .met(.limit) : .limitNotReached
    }

    /// The 7-day window of a reading that is not from before a reset.
    static func weekly(_ account: Account?, _ now: Date) -> (used: Double?, reset: Date)? { window(\.sevenDay, account, now) }

    static func window(_ path: KeyPath<Usage, UsageWindow?>, _ account: Account?, _ now: Date) -> (used: Double?, reset: Date)? {
        guard account?.usageStatus == "ok", let window = account?.usage?[keyPath: path],
              let reset = window.resetsAt.flatMap(AccountsBlock.parseDate), reset > now else { return nil }
        return (window.pct, reset)
    }

    /// Why an unused account cannot be taken now, or nil when it can.
    static func obstacle(_ step: SwitchPlan.Step, _ accounts: [Account], _ now: Date) -> String? {
        // It would be left again at once.
        if let time = step.leave.time, now >= time { return "its leave time \(SwitchAt.timestamp(time)) has passed" }
        let reading = reading(step.email, accounts, now)
        guard case .known(let used) = reading else { return "usage \(reading.text)" }
        return used < step.leave.fullFrom ? nil : "full at \(reading.text)"
    }
}
