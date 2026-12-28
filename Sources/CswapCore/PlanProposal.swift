import Foundation

/// Everything the user needs to see before agreeing to a plan. `--dry-run` prints it for Claude to discuss.
struct PlanProposal {
    let plan: SwitchPlan
    let accounts: [Account]
    let now: Date
    /// Known only when the plan is to replace one that runs. A proposal does not read the logs.
    var limitErrors: LimitErrors?

    private var leavesNow: Bool {
        PlanDecision.state(plan.steps[0].leave, accounts.first { $0.email == plan.steps[0].email }, reset: nil, errors: limitErrors, now).isMet
    }

    /// Whether 100% is the limit of an account at any time.
    private var usesLimit: Bool {
        plan.steps.contains { $0.leave.mostUsed >= LeaveCondition.lastHourLimit }
    }

    /// The order as given, and a better one if there is one.
    var outlook: PlanOutlook { PlanOutlook(plan.steps, accounts, leavesNow: leavesNow, now: now, until: plan.until) }
    var better: PlanOutlook? { PlanOutlook.suggestion(insteadOf: outlook, accounts, leavesNow: leavesNow, now: now, until: plan.until) }

    /// Accounts that will or may reset before their turn and for which the user has not chosen yet.
    var questions: [PlanOutlook.Risk] {
        outlook.risks.filter { risk in plan.steps.first { $0.email == risk.email }?.afterReset == nil }
    }

    var text: String {
        (["plan until \(SwitchAt.timestamp(plan.until)), checking every \(Int(plan.interval)) s, rules: \(plan.rules.text)"] + stepLines
            + questionLines + orderLines + ["what happens in each case:"] + routes.map { "  \($0.id) \($0.when): \($0.result)" } + [
                "not covered:",
                "  use on another computer or claude.ai counts only once cswap reports it",
                "  limits per model, such as Fable, are not counted",
                "  between two checks (\(Int(plan.interval)) s) an account can pass its limit, and requests can fail until the switch",
            ] + (usesLimit ? ["  at 100% at least one request fails before the switch; the session it stops is told to go on 2 to 7 minutes after it"] : []) + [
                "  quota that is spent does not come back",
            ]).joined(separator: "\n")
    }

    private var stepLines: [String] {
        plan.steps.enumerated().map { index, step in
            let account = accounts.first { $0.email == step.email }
            let reset = PlanDecision.weekly(account, now)?.reset
            var line = "  \(index + 1). \(step.email): \(UsageReading(account, now: now).text) now, "
                + "7-day reset \(reset.map(SwitchAt.timestamp) ?? "unknown"), leaves at \(step.leave.text)"
            if index > 0, let choice = step.afterReset { line += "; if it resets before its turn, it \(choice.text)" }
            return line
        } + (usesLimit ? ["  100% means that a request was stopped by the limit, not the percentage that is shown"] : [])
            + ["  the account that is taken last stays in use after the plan"]
    }

    private var questionLines: [String] {
        guard !questions.isEmpty else { return [] }
        return ["ask the user what to do after a reset before the account's turn, keep its place or move to the end (--after-reset keep | end):"]
            + questions.map { risk in
                let certain = risk.isFull ? "will reset before its turn, because it is full now" : "may reset before its turn"
                return "  \(risk.email) resets \(SwitchAt.timestamp(risk.reset)) and \(certain)"
            }
    }

    private var orderLines: [String] {
        let given = ["quota that this order can lose:"] + outlook.lossLines.map { "  \($0)" }
        guard let better else { return given }
        return given + ["another order can save more quota, soonest reset first: \(better.orderText)"] + better.lossLines.map { "  \($0)" }
    }

    struct Route: Equatable {
        let id: String
        let when: String
        let result: String
    }

    /// The closed list of routes in issue 16, with what this plan does in each.
    var routes: [Route] {
        let names = { (steps: [SwitchPlan.Step]) in steps.map(\.email).joined(separator: ", ") }
        let leaving = plan.steps.filter(\.leave.leavesAtReset), staying = plan.steps.filter { !$0.leave.leavesAtReset }
        let atReset = [
            leaving.isEmpty ? nil : "\(names(leaving)): switch to the next free account",
            staying.isEmpty ? nil : "\(names(staying)): stay, because a condition was given",
        ].compactMap { $0 }.joined(separator: "; ")

        let others = plan.steps.dropFirst()
        let asked = Set(questions.map(\.email))
        let early = AfterReset.allCases.compactMap { choice -> String? in
            let chosen = others.filter { $0.afterReset == choice }
            return chosen.isEmpty ? nil : "\(names(Array(chosen))): \(choice == .keep ? "keep the place" : "move to the end")"
        } + [others.filter { $0.afterReset == nil }].filter { !$0.isEmpty }.map { steps in
            let open = steps.contains { asked.contains($0.email) } ? "not chosen yet, " : ""
            return "\(names(steps)): \(open)keep the place, and Claude asks if another order can then save more quota"
        }
        return [
            Route(id: "R1", when: "an account meets its limit before its reset", result: "one switch to the next free account; its reset then changes nothing"
                + (usesLimit ? "; an account that only shows 100% is not left yet" : "")),
            Route(id: "R2", when: "an account reaches its reset below its limit", result: atReset),
            Route(id: "R3", when: "the user switches to the next account by hand", result: "the plan ends without a switch"),
            Route(id: "R4", when: "the user switches to another account by hand", result: "the plan ends and does not switch back"),
            Route(id: "R5", when: "the next account is full", result: "it is passed over; while every account is full, the plan stays on the one in use, also at its reset"),
            Route(id: "R6", when: "the usage of the next account cannot be read", result: "another free account is taken; if there is none, the plan waits and reads again"),
            Route(id: "R7", when: "cswap cannot be read, or the Mac sleeps", result: "decided at the next reading, by what it shows then"),
            Route(id: "R8", when: "an account resets before its turn", result: early.joined(separator: "; ")),
            Route(id: "R9", when: "a switch fails", result: "tried again after 1, 2, 5 and then every 10 minutes"),
            Route(id: "R10", when: "the end time passes", result: "the plan ends without a switch, and the next session start reports it"),
        ]
    }
}
