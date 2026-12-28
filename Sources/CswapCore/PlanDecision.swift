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
        guard isMet(plan.leave(active), accounts.first { $0.email == active }, now) else { return .wait(.staying) }

        var skipped: [SkippedAccount] = []
        for step in progress.unused {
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

    private static func isMet(_ condition: LeaveCondition, _ account: Account?, _ now: Date) -> Bool {
        if let time = condition.time, now >= time { return true }
        guard case .known(let used) = UsageReading(account, now: now) else { return false }
        let weeklyReset = account?.usage?.sevenDay?.resetsAt.flatMap(AccountsBlock.parseDate)
        return used >= condition.limit(weeklyReset: weeklyReset, now: now)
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
