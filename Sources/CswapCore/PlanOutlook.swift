import Foundation

/// How an order of accounts compares with the resets that cswap reports. Nothing here estimates the pace of use.
///
/// It follows the plan in the slowest case, in which no account is used up before its own condition in time:
/// an account that resets before its turn there may do so in the plan, and what it has left is lost at that reset.
struct PlanOutlook: Equatable {
    struct Risk: Equatable {
        let email: String
        let reset: Date
        /// Usage left at the last reading, in percent of the account's 7-day window.
        let left: Double
        /// The accounts that come before it, and what they have left. Only if that is used up first is nothing lost.
        let ahead: [String]
        let leftAhead: Double
        /// It is full now, so it cannot be taken before its reset.
        let isFull: Bool
    }

    let steps: [SwitchPlan.Step]
    /// In the order of the resets.
    let risks: [Risk]

    var lost: Double { risks.map(\.left).reduce(0, +) }

    /// Loses less than `other`, or the same only if more had to be used up first.
    func isBetter(than other: PlanOutlook) -> Bool {
        let ahead = risks.filter { $0.left > 0 }.map(\.leftAhead).reduce(0, +)
        let otherAhead = other.risks.filter { $0.left > 0 }.map(\.leftAhead).reduce(0, +)
        return lost < other.lost || (lost == other.lost && ahead < otherAhead)
    }

    // MARK: - From readings

    private struct State {
        let step: SwitchPlan.Step
        var reset: Date?
        var left: Double
        var isFull: Bool

        init(_ step: SwitchPlan.Step, _ accounts: [Account], _ now: Date) {
            let account = accounts.first { $0.email == step.email }
            let weekly = PlanDecision.weekly(account, now)
            self.step = step
            reset = weekly?.reset
            let most = step.leave.mostUsed
            left = weekly?.used.map { max(0, most - $0) } ?? 0
            isFull = weekly?.used.map { $0 >= step.leave.fullFrom } ?? false
        }

        private func hasReset(_ time: Date) -> Bool { reset.map { $0 <= time } ?? false }

        func isFree(at time: Date) -> Bool { !isFull || hasReset(time) }
        func left(at time: Date) -> Double { hasReset(time) ? step.leave.mostUsed : left }

        /// When it is left at the latest, if it is taken at `time`.
        func leaves(takenAt time: Date) -> Date {
            switch step.leave {
            case .usage: return .distantFuture
            case .time(let date): return max(date, time)
            case .standard, .useUp: return reset.map { $0 > time ? $0 : $0 + 7 * 86400 } ?? .distantFuture
            }
        }
    }

    /// `steps` starts with the account in use. `leavesNow` when its condition is already met.
    init(_ steps: [SwitchPlan.Step], _ accounts: [Account], leavesNow: Bool = false, now: Date, until: Date) {
        self.steps = steps
        var waiting = steps.map { State($0, accounts, now) }
        guard !waiting.isEmpty else { risks = []; return }
        var current = waiting.removeFirst()
        var time = leavesNow ? now : min(until, current.leaves(takenAt: now))
        var ahead = [current]
        var found: [Risk] = []
        var counted: Set<String> = []

        /// Notes the resets up to `time`, in their order.
        func noteResets() {
            while let (index, reset) = waiting.enumerated()
                .compactMap({ index, state in counted.contains(state.step.email) ? nil : state.reset.map { (index, $0) } })
                .filter({ $0.1 <= time }).min(by: { $0.1 < $1.1 }) {
                let state = waiting[index]
                counted.insert(state.step.email)
                // What comes before it: the accounts used so far, and the free ones that wait before it.
                let first = waiting[..<index].filter { $0.isFree(at: reset) }
                found.append(Risk(email: state.step.email, reset: reset, left: state.left, ahead: (ahead + first).map(\.step.email),
                                  leftAhead: (ahead.map(\.left) + first.map { $0.left(at: reset) }).reduce(0, +), isFull: state.isFull))
                // The ones the user moves to the end after a reset, as in `PlanProgress.queue`.
                if state.step.afterReset == .end { waiting.append(waiting.remove(at: index)) }
            }
        }

        noteResets()
        while !waiting.isEmpty, time < until {
            guard let index = waiting.firstIndex(where: { $0.isFree(at: time) }) else {
                // All are full: the plan stays where it is until one resets.
                guard let next = waiting.compactMap(\.reset).filter({ $0 > time }).min() else { break }
                time = min(until, next)
                noteResets()
                continue
            }
            current = waiting.remove(at: index)
            current.left = current.left(at: time)
            ahead.append(current)
            time = min(until, current.leaves(takenAt: time))
            noteResets()
        }
        risks = found.sorted { $0.reset < $1.reset }
    }

    /// The order by the soonest reset, if it is better than `given`. Where the user has not chosen, an account that resets
    /// before its turn then moves to the end if that saves more: it has a whole week again, and the ones after it do not.
    static func suggestion(insteadOf given: PlanOutlook, _ accounts: [Account], leavesNow: Bool, now: Date, until: Date) -> PlanOutlook? {
        let order = soonestFirst(given.steps, accounts, now: now)
        let moving = order.enumerated().map { index, step in
            index == 0 || step.afterReset != nil ? step : SwitchPlan.Step(email: step.email, leave: step.leave, afterReset: .end)
        }
        let kept = PlanOutlook(order, accounts, leavesNow: leavesNow, now: now, until: until)
        let moved = PlanOutlook(moving, accounts, leavesNow: leavesNow, now: now, until: until)
        let best = moved.isBetter(than: kept) ? moved : kept
        return best.isBetter(than: given) ? best : nil
    }

    /// The account in use, then the others by their next 7-day reset, soonest first. An unknown reset comes last.
    static func soonestFirst(_ steps: [SwitchPlan.Step], _ accounts: [Account], now: Date) -> [SwitchPlan.Step] {
        let rest = steps.dropFirst().enumerated().map { index, step in
            (step: step, reset: State(step, accounts, now).reset ?? .distantFuture, index: index)
        }
        return Array(steps.prefix(1)) + rest.sorted { ($0.reset, $0.index) < ($1.reset, $1.index) }.map(\.step)
    }

    // MARK: - Text

    /// The order, with what happens to the accounts that can reset before their turn.
    var orderText: String {
        steps.map { step in
            step.afterReset == .end && risks.contains { $0.email == step.email } ? "\(step.email) (to the end if it resets before its turn)" : step.email
        }.joined(separator: ", ")
    }

    /// One line per account that can lose quota.
    var lossLines: [String] {
        let lines = risks.filter { $0.left > 0 }.map { risk in
            "\(risk.email): up to \(AccountsBlock.formatPercent(risk.left)) is lost at its reset \(SwitchAt.timestamp(risk.reset)), unless "
                + "\(risk.ahead.joined(separator: " and ")) (\(AccountsBlock.formatPercent(risk.leftAhead)) left) \(risk.ahead.count == 1 ? "is" : "are") left before it"
        }
        return lines.isEmpty ? ["nothing is known to be lost"] : lines
    }
}

extension LeaveCondition {
    /// The usage up to which an account can be used in a plan.
    var mostUsed: Double {
        if case .usage(let percent) = self { return percent }
        return Self.lastHourLimit
    }
}
