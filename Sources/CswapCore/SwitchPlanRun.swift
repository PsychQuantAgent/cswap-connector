import Foundation

/// Runs a plan with the parts of `switch-at`: the same reader, switcher, clock and log.
extension SwitchAt {
    // MARK: - Before registering

    /// Checks a plan against the account list and returns it as text, with its end time and the usage read now.
    /// `replacing` is the progress of the plan it is to replace.
    public func check(_ plan: SwitchPlan, replacing: PlanProgress? = nil) -> Result<String, SwitchAtOutcome> {
        firstRead().mapError { SwitchAtOutcome(exit: .cannotRead, line: $0.message) }
            .flatMap { accounts in check(plan, accounts, replacing).map { failed in .failure(failed) } ?? .success(describe(plan, accounts, replacing)) }
    }

    /// Reads once, prints the plan, and returns what it would do now.
    public func preview(steps: [SwitchPlan.Step], until: Date?, interval: TimeInterval, replacing: PlanProgress? = nil) -> SwitchAtOutcome {
        let accounts: [Account]
        switch firstRead() {
        case .failure(let failure): return SwitchAtOutcome(exit: .cannotRead, line: failure.message)
        case .success(let read): accounts = read
        }
        guard let until = until ?? steps.compactMap({ weeklyReset(of: $0.email, in: accounts) }).max() else {
            return SwitchAtOutcome(exit: .badArguments, line: "cswap reports no 7-day reset time for these accounts; pass --until")
        }
        let plan = SwitchPlan(steps: steps, until: until, interval: interval)
        if let failed = check(plan, accounts, replacing) { return failed }
        log(describe(plan, accounts, replacing))

        let progress = PlanProgress(plan: plan, startedAt: now(), limitErrors: replacing?.limitErrors).noting(accounts, now: now())
        let status = "\(progress.current) is at \(used(progress.current, accounts))"
        switch PlanDecision.decide(plan: plan, progress: progress, accounts: accounts, now: now()) {
        case .switchTo(let email, let skipped):
            let skipping = skipped.isEmpty ? "" : ", skipping " + skipped.map { "\($0.email) (\($0.reason))" }.joined(separator: ", ")
            return SwitchAtOutcome(exit: .switched, line: "would switch: to \(email) now\(skipping)")
        case .wait(.noneAvailable):
            return SwitchAtOutcome(
                exit: .wouldWait, line: "would keep waiting: \(status), but no unused account can be taken: \(obstacles(progress, accounts))")
        case .stop(let reason):
            return SwitchAtOutcome(exit: .untilPassed, line: progress.ending(reason, at: now()).endLine)
        case .wait, .confirmed:
            return SwitchAtOutcome(
                exit: .wouldWait, line: "would keep waiting: \(status) and leaves at \(plan.leave(progress.current).text(reset: progress.resets[progress.current]))")
        }
    }

    private func check(_ plan: SwitchPlan, _ accounts: [Account], _ replacing: PlanProgress?) -> SwitchAtOutcome? {
        for step in plan.steps {
            if let error = SwitchAtOptions.check("--account", step.email, in: accounts) {
                return SwitchAtOutcome(exit: .badArguments, line: error.message)
            }
        }
        if let error = plan.lateLeaveTime { return SwitchAtOutcome(exit: .badArguments, line: error.message) }
        if let error = replacing.flatMap({ plan.reused(from: $0) }) { return SwitchAtOutcome(exit: .badArguments, line: error.message) }
        let first = plan.steps[0].email
        guard let active = active(accounts) else {
            return SwitchAtOutcome(exit: .activeChanged, line: "not started: cswap reports no active account")
        }
        return active == first ? nil : SwitchAtOutcome(
            exit: .activeChanged, line: "not started: the active account is \(active), not \(first), the first account of the plan")
    }

    private func describe(_ plan: SwitchPlan, _ accounts: [Account], _ replacing: PlanProgress?) -> String {
        PlanProposal(plan: plan, accounts: accounts, now: now(), limitErrors: replacing?.limitErrors).text
    }

    private func obstacles(_ progress: PlanProgress, _ accounts: [Account]) -> String {
        progress.unused.map { "\($0.email) \(PlanDecision.obstacle($0, accounts, now()) ?? used($0.email, accounts))" }.joined(separator: ", ")
    }

    // MARK: - The registered run

    /// Starts or continues a registered plan and returns its progress once it has ended.
    /// `cancel` ends it from outside, so it never returns with that reason.
    /// `ask` gets a question for the user, which changes nothing in the plan.
    func resume(_ plan: SwitchPlan, store: PlanProgressStore, limits: LimitErrorSearch, ask: (String) -> Void = { _ in }) -> PlanProgress {
        var progress = PlanProgress(plan: plan, startedAt: now())
        if let stored = store.load(), stored.plan == plan {
            progress = stored
        } else {
            log("no stored progress for this plan; starting with its first account")
        }
        // It ended, and the process stopped before the LaunchAgent was removed.
        if progress.ended != nil { return progress }

        var unsaved = false
        func save(_ next: PlanProgress) -> Bool {
            progress = next
            let error = store.save(next)
            if let error, !unsaved { log("could not store the progress, so no switch is made until that works: \(error)") }
            unsaved = error != nil
            return !unsaved
        }
        _ = save(progress)
        log("\(plan.text); now on \(progress.current), which it leaves at \(plan.leave(progress.current).text)")

        var lastStatus = ""
        while true {
            let over = progress.unused.isEmpty || (now() >= plan.until && progress.attempts.allSatisfy(\.settled))
            // Each read creates Foundation process and pipe objects; free them now, since this can run for days.
            let reading = over ? nil : autoreleasepool { reader.accounts() }
            let accounts = try? reading?.get()
            let decision = PlanDecision.decide(plan: plan, progress: progress, accounts: accounts, now: now())
            var canReadLogs = true
            // The logs can be large, so they are read only when a limit error would decide.
            if decision == .wait(.limitNotReached) {
                let errors = limits.look(since: progress.countsErrorsFrom, now: now())
                canReadLogs = errors != nil
                let found = progress.finding(errors ?? LimitErrors(), now: now())
                if found != progress { _ = save(found) }
                // The look can take seconds, in which someone can switch by hand. So the accounts are read again before a switch.
                if PlanDecision.decide(plan: plan, progress: progress, accounts: accounts, now: now()) != decision { continue }
            }
            if let reading {
                let status = statusLine(reading, progress, decision, canReadLogs: canReadLogs)
                if status != lastStatus { log(status) }
                lastStatus = status
            }
            var noted = accounts.map { progress.noting($0, now: now()) } ?? progress
            if let accounts, case .wait = decision {
                let (considered, question) = PlanQuestion.consider(noted, accounts, now: now())
                if let question {
                    ask(question)
                    log("asked for the user's choice, because an account has reset before its turn; the plan goes on unchanged")
                }
                noted = considered
            }
            if unsaved || noted != progress { _ = save(noted) }

            switch decision {
            case .stop(let reason):
                _ = save(progress.ending(reason, at: now()))
                return progress
            case .confirmed(let email):
                confirm(email)
            case .switchTo(let email, let skipped):
                let attempt = PlannedSwitch(
                    from: progress.current, to: email, startedAt: now(),
                    fromUsed: used(progress.current, accounts ?? []), toUsed: used(email, accounts ?? []), skipped: skipped,
                    why: why(plan.leave(progress.current), progress.current, accounts ?? [], reset: progress.resets[progress.current], errors: progress.limitErrors),
                    limits: LimitErrors.resets(of: accounts?.first { $0.email == progress.current }, now: now()))
                let before = progress
                // Stored first: after a crash, the plan must know its own switch from a manual one.
                guard save(progress.trying(attempt)) else {
                    progress = before
                    break
                }
                let lastError = before.attempts.last?.error
                if let failed = self.attempt(email) {
                    if failed.error != lastError { log("switch attempt failed: \(failed.error); trying again") }
                    _ = save(progress.failing(failed.error, exited: failed.exited, active: failed.active, at: now()))
                } else {
                    confirm(email)
                }
            case .wait:
                break
            }
            if progress.unused.isEmpty { continue }
            let leave = plan.leave(progress.current)
            let reset = leave.leavesAtReset ? progress.resets[progress.current] : nil
            let next = [plan.until, leave.time, reset].compactMap { $0 }.filter { $0 > now() }.min() ?? now()
            sleep(min(plan.interval, next.timeIntervalSince(now())))
        }

        func confirm(_ email: String) {
            _ = save(progress.confirming(email, at: now()))
            guard let made = progress.switches.last else { return }
            log("switched: \(made.to) is now active (\(made.from) \(made.fromUsed), \(made.to) \(made.toUsed))")
            announce(SwitchNotice(from: made.from, to: made.to, why: made.why, toUsed: made.toUsed, at: made.startedAt, limits: made.limits ?? LimitErrors()))
        }
    }

    private func statusLine(_ reading: Result<[Account], ReaderFailure>, _ progress: PlanProgress, _ decision: PlanDecision, canReadLogs: Bool) -> String {
        switch reading {
        case .failure(let failure):
            return "no reading, still checking: \(failure.message)"
        case .success(let accounts):
            let line = ([progress.current] + progress.unused.map(\.email)).map { "\($0) \(used($0, accounts))" }.joined(separator: ", ")
            switch decision {
            case .wait(.noActiveAccount): return line + "; cswap reports no active account"
            case .wait(.interruptedSwitch(let email)): return line + "; the switch to \(email) was interrupted and may still finish"
            case .wait(.limitNotReached):
                return "\(line); \(limitNotReached(progress.current, accounts, canReadLogs: canReadLogs))"
            case .wait(.noneAvailable): return "\(line); \(progress.current) can be left, but no unused account can be taken"
            default: return line
            }
        }
    }
}

extension SwitchPlan {
    /// A plan uses each account once, also across a replacement, except the one in use, which it starts from.
    func reused(from old: PlanProgress) -> SwitchAtArgumentError? {
        steps.dropFirst().first { old.left.contains($0.email) }
            .map { SwitchAtArgumentError(message: "\($0.email) was already used by the running plan, and a plan uses each account once") }
    }
}
