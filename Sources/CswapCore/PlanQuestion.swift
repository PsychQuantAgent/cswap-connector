import Foundation

/// A question for the user that came up while a plan runs. The plan goes on unchanged; only the user can change the order.
public struct PlanQuestion: Sendable {
    static let heading = "cswap plan question:"
    static let instruction = """
        This is shown once. Ask the user, showing both orders and what each can lose. The confirmed plan goes on unchanged. \
        Replace it only if the user agrees to a new plan in this conversation; the cswap-switch skill says how.
        """

    let root: URL
    let label: String

    public init(root: URL, label: String) {
        self.root = root
        self.label = label
    }

    var url: URL { root.appendingPathComponent("\(label).question.txt") }

    func write(_ text: String) {
        try? Data(text.utf8).write(to: url, options: .atomic)
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }

    /// Returns a waiting question and removes it. Of several sessions, one gets it. Without one this is a single system call.
    public func take() -> String? {
        let claimed = root.appendingPathComponent("claimed-\(UUID().uuidString)")
        guard rename(url.path, claimed.path) == 0 else { return nil }
        defer { try? FileManager.default.removeItem(at: claimed) }
        return (try? String(contentsOf: claimed, encoding: .utf8)).map { "\($0)\n\n\(Self.instruction)" }
    }

    // MARK: - When to ask

    /// Looks at resets of unused accounts that the plan has no answer for, each reset once.
    /// Returns the progress with these marked, and the question if another order would lose less.
    static func consider(_ progress: PlanProgress, _ accounts: [Account], now: Date) -> (PlanProgress, String?) {
        let plan = progress.plan
        let open = progress.unused.compactMap { step -> (String, Date)? in
            // The new window must be reported, or the orders cannot be compared.
            guard step.afterReset == nil, let reset = progress.hasReset(step.email, now), progress.considered[step.email] != reset,
                  PlanDecision.weekly(accounts.first { $0.email == step.email }, now) != nil else { return nil }
            return (step.email, reset)
        }
        guard !open.isEmpty else { return (progress, nil) }
        let considered = progress.considering(Dictionary(uniqueKeysWithValues: open))

        let current = SwitchPlan.Step(email: progress.current, leave: plan.leave(progress.current))
        let steps = [current] + progress.queue(now)
        let leavesNow = PlanDecision.state(
            current.leave, accounts.first { $0.email == current.email }, reset: progress.resets[current.email], errors: progress.limitErrors, now) == .met
        let confirmed = PlanOutlook(steps, accounts, leavesNow: leavesNow, now: now, until: plan.until)
        guard let other = PlanOutlook.suggestion(insteadOf: confirmed, accounts, leavesNow: leavesNow, now: now, until: plan.until) else {
            return (considered, nil)
        }

        let resets = progress.unused.compactMap { step in
            step.afterReset == nil ? progress.hasReset(step.email, now).map { "\(step.email) (\(SwitchAt.timestamp($0)))" } : nil
        }
        let lines = ["\(heading) as of \(SwitchAt.timestamp(now)), these accounts of the running plan have reset before their turn: \(resets.joined(separator: ", ")). Another order of the accounts can save more quota."]
            + ["confirmed order: \(confirmed.orderText)"] + confirmed.lossLines.map { "  \($0)" }
            + ["soonest reset first: \(other.orderText)"] + other.lossLines.map { "  \($0)" }
        return (considered, lines.joined(separator: "\n"))
    }
}
