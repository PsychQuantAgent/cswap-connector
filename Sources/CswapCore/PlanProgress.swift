import Foundation

/// The closed list of ways a plan ends.
public enum PlanEnd: Codable, Equatable, Sendable {
    /// The plan switched to its last unused account.
    case lastAccount
    case deadline
    /// This account is active, and the plan did not put it there.
    case switchedByHand(String)
    case cancelled
    /// The user agreed to another plan, which runs now.
    case replaced
}

public struct SkippedAccount: Codable, Equatable, Sendable {
    public let email: String
    public let reason: String
}

/// One switch of a plan, tried or made, with what was read when it was decided.
public struct PlannedSwitch: Codable, Equatable, Sendable {
    public let from: String
    public let to: String
    public let startedAt: Date
    public let fromUsed: String
    public let toUsed: String
    /// The unused accounts before `to` in the plan that could not be taken.
    public let skipped: [SkippedAccount]
    /// For the notice to running sessions. nil in files from 0.6.0 and older.
    var why: String?
    var limits: LimitErrors?
    /// How often a switch to this account was tried for this step.
    public var attempts = 1
    /// False while `cswap switch` runs. Still false in the file after a crash during the switch.
    public var finished = false
    /// One of the tries was never seen to end, so it may still take effect.
    var lingering = false
    /// Every try ended by itself, and a later read still showed `from`. It can no longer turn out to
    /// have worked, so if `to` is active after that, someone switched by hand.
    var settled = false
    public var error: String?
}

/// How far a plan has come. A value; every change returns a new one.
public struct PlanProgress: Codable, Equatable, Sendable {
    public struct Ended: Codable, Equatable, Sendable {
        public let reason: PlanEnd
        public let at: Date
    }

    public let plan: SwitchPlan
    /// The account the plan last put in use, at first the one it started with.
    public private(set) var current: String
    public private(set) var since: Date
    public private(set) var switches: [PlannedSwitch] = []
    /// Tried since the last switch that worked, at most one per account. One that is not settled can
    /// still turn out to have worked, so its account does not count as chosen by hand.
    public private(set) var attempts: [PlannedSwitch] = []
    /// Stored, so that a restart does not try again sooner.
    private(set) var retry = RetryWait()
    /// What the last read said about each account that was unused then.
    private(set) var lastRead: [String: String] = [:]
    /// The 7-day reset of each account as last reported before it passed. One that has passed stays, so that
    /// it is noticed at any later read, until the account is taken: then the next one counts.
    private(set) var resets: [String: Date] = [:]
    /// The resets of unused accounts that were looked at for a better order, so that each is asked about once.
    private(set) var considered: [String: Date] = [:]
    /// Found in the session logs since the account in use was taken. nil also in files from 0.5.0 and older.
    private(set) var limitErrors: LimitErrors?
    /// The usage the account in use shows while only a limit error is missing before it is left.
    private(set) var notStopped: String?
    /// Accounts that plans replaced by this one had used.
    let usedBefore: [String]
    public private(set) var ended: Ended?

    /// After a switch, sessions go on with the login of the account before for about 30 seconds.
    static let oldLogin: TimeInterval = 120

    /// `limitErrors` are those of the first account, if a plan that this one replaces was already on it.
    init(plan: SwitchPlan, startedAt: Date, usedBefore: [String] = [], limitErrors: LimitErrors? = nil) {
        self.plan = plan
        self.usedBefore = usedBefore
        self.limitErrors = limitErrors
        current = plan.steps.first?.email ?? ""
        since = startedAt
    }

    /// The accounts the plan has never put in use, in plan order.
    var unused: [SwitchPlan.Step] {
        let used = Set(switches.map(\.from) + [current])
        return plan.steps.filter { !used.contains($0.email) }
    }

    /// All accounts that were left, also by the plans this one replaced.
    var left: [String] { usedBefore + switches.map(\.from) }

    /// When this unused account has reset since it is in the plan, or nil.
    func hasReset(_ email: String, _ now: Date) -> Date? { resets[email].flatMap { $0 <= now ? $0 : nil } }

    /// The unused accounts in the order in which they are taken: the ones the user moves to the end after a reset
    /// come last, in the order of their resets.
    func queue(_ now: Date) -> [SwitchPlan.Step] {
        let moved = unused.enumerated()
            .compactMap { index, step in step.afterReset == .end ? hasReset(step.email, now).map { (step: step, at: $0, index: index) } : nil }
            .sorted { ($0.at, $0.index) < ($1.at, $1.index) }.map(\.step)
        return unused.filter { step in !moved.contains { $0.email == step.email } } + moved
    }

    /// Limit errors logged after this can belong to the account in use.
    var countsErrorsFrom: Date { switches.isEmpty ? since : since + Self.oldLogin }

    func finding(_ errors: LimitErrors, now: Date) -> PlanProgress {
        guard !errors.isEmpty else { return self }
        var next = self
        next.limitErrors = errors.merging(limitErrors ?? LimitErrors(), now: now)
        return next
    }

    func considering(_ resets: [String: Date]) -> PlanProgress {
        var next = self
        next.considered.merge(resets) { $1 }
        return next
    }

    func trying(_ attempt: PlannedSwitch) -> PlanProgress {
        var next = self
        var attempt = attempt
        if let earlier = attempts.first(where: { $0.to == attempt.to }) {
            attempt.attempts += earlier.attempts
            attempt.lingering = earlier.lingering || !earlier.finished
        }
        next.attempts = attempts.filter { $0.to != attempt.to } + [attempt]
        // Counts as failed until it is confirmed, so a crash during the switch is waited out too.
        next.retry = retry.failing(at: attempt.startedAt)
        return next
    }

    /// The last attempt came back without `to` being active. `exited` is false when cswap did not end by itself,
    /// `active` is the active account in the read after it.
    func failing(_ error: String, exited: Bool, active: String?, at date: Date) -> PlanProgress {
        var next = self
        guard var last = next.attempts.popLast() else { return self }
        last.finished = true
        last.lingering = last.lingering || !exited
        last.error = error
        next.attempts.append(last)
        next.retry = retry.counting(from: date)
        return active == current ? next.settling() : next
    }

    /// A read after all attempts so far still shows `current` in use.
    private func settling() -> PlanProgress {
        var next = self
        next.attempts = attempts.map { attempt in
            var attempt = attempt
            attempt.settled = attempt.settled || (attempt.finished && !attempt.lingering)
            return attempt
        }
        return next
    }

    /// Takes in a read made after all attempts so far.
    func noting(_ accounts: [Account], now: Date) -> PlanProgress {
        var next = accounts.first { $0.active == true }?.email == current ? settling() : self
        next.lastRead = Dictionary(uniqueKeysWithValues: unused.map { step in
            let free = "free at \(PlanDecision.reading(step.email, accounts, now).text)"
            return (step.email, PlanDecision.obstacle(step, accounts, now) ?? free)
        })
        for step in plan.steps where next.resets[step.email].map({ $0 > now }) ?? true {
            guard let reported = PlanDecision.weekly(accounts.first(where: { $0.email == step.email }), now)?.reset else { continue }
            next.resets[step.email] = reported
        }
        let account = accounts.first { $0.email == current }
        let state = PlanDecision.state(plan.leave(current), account, reset: next.resets[current], errors: limitErrors, now)
        next.notStopped = state == .limitNotReached ? UsageReading(account, now: now).text : nil
        return next
    }

    /// The attempt to switch to `email` worked, as seen at `now`.
    func confirming(_ email: String, at now: Date) -> PlanProgress {
        guard var made = attempts.first(where: { $0.to == email }) else { return self }
        made.finished = true
        made.error = nil
        var next = self
        next.switches.append(made)
        next.attempts = []
        next.retry = RetryWait()
        next.current = email
        next.since = made.startedAt
        next.limitErrors = nil
        next.notStopped = nil
        // A reset before its turn, or while the switch ran, does not count for its time in use.
        if hasReset(email, now) != nil { next.resets[email] = nil }
        return next
    }

    func ending(_ reason: PlanEnd, at date: Date) -> PlanProgress {
        var next = self
        next.ended = Ended(reason: reason, at: date)
        return next
    }

    // MARK: - Text

    private var reasonText: String {
        switch ended?.reason {
        case .lastAccount: return "it switched to its last unused account, \(current)"
        case .deadline: return "the deadline \(SwitchAt.timestamp(plan.until)) passed"
        case .switchedByHand(let active): return "\(active) is active instead of \(current), so someone switched by hand"
        case .cancelled: return "it was cancelled"
        case .replaced: return "a new plan took its place"
        case nil: return "it has not ended"
        }
    }

    /// The last line of the log.
    public var endLine: String { "plan ended: \(reasonText)" }

    /// What the next session start tells Claude.
    public var report: String {
        var lines = ["\(EndReports.heading) the switch plan ended at \(SwitchAt.timestamp(ended?.at ?? since)): \(reasonText)."]
        lines += switches.map { made in
            let skipped = made.skipped.map { "\($0.email) (\($0.reason))" }.joined(separator: ", ")
            return "  \(SwitchAt.timestamp(made.startedAt)) \(made.from) (\(made.fromUsed)) -> \(made.to) (\(made.toUsed))"
                + (skipped.isEmpty ? "" : ", skipped \(skipped)")
        }
        if switches.isEmpty { lines.append("  no switch was made") }
        lines += attempts.map { attempt in
            guard attempt.finished else {
                return "  a switch to \(attempt.to) had started and may still have finished; check which account is active"
            }
            return "  \(attempt.attempts) failed attempt\(attempt.attempts == 1 ? "" : "s") to switch to \(attempt.to); the last: \(attempt.error ?? "no reason given")"
        }
        lines += unused.map { "  never used: \($0.email), \(read($0))" }
        return lines.joined(separator: "\n")
    }

    /// The current step and the state of every account, for `--status`.
    var statusLines: [String] {
        let step = "step \(switches.count + 1) of \(plan.steps.count): \(current) since \(SwitchAt.timestamp(since))"
        let accounts = plan.steps.enumerated().map { "  \($0 + 1). \($1.email): \(state(of: $1))" }
        guard ended == nil, attempts.last?.finished == true, let until = retry.until else { return [step] + accounts }
        return [step] + accounts + ["  the last switch attempt failed; the next one is not before \(SwitchAt.timestamp(until))"]
    }

    private func read(_ step: SwitchPlan.Step) -> String {
        lastRead[step.email].map { "\($0) when last read" } ?? "not read yet"
    }

    private func state(of step: SwitchPlan.Step) -> String {
        if step.email == current {
            let shown = notStopped.map { "shows \($0) but no request stopped by its limit was found yet, " } ?? ""
            return ended == nil ? "in use, \(shown)leaves at \(step.leave.text(reset: resets[step.email]))" : "in use when the plan ended"
        }
        if let left = switches.first(where: { $0.from == step.email }) {
            return "used, left \(SwitchAt.timestamp(left.startedAt)) at \(left.fromUsed)"
        }
        guard ended == nil else { return "never used, \(read(step))" }
        let place = step.afterReset == .end ? ", moves to the end after a reset before its turn" : ""
        let unused = "not used yet, \(lastRead[step.email] == nil ? "" : read(step) + ", ")leaves at \(step.leave.text)\(place)"
        for made in switches.reversed() {
            guard let skipped = made.skipped.first(where: { $0.email == step.email }) else { continue }
            return "skipped \(SwitchAt.timestamp(made.startedAt)) (\(skipped.reason)), \(unused)"
        }
        return unused
    }
}

/// The progress file of the registered plan, so that a restart or a crash repeats no switch.
struct PlanProgressStore {
    let root: URL
    let label: String

    var url: URL { root.appendingPathComponent("\(label).plan.json") }

    func load() -> PlanProgress? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: url)).flatMap { try? decoder.decode(PlanProgress.self, from: $0) }
    }

    /// Returns nil, or why the progress could not be stored.
    @discardableResult
    func save(_ progress: PlanProgress) -> String? {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        do {
            try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
            try encoder.encode(progress).write(to: url, options: .atomic)
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func remove() {
        try? FileManager.default.removeItem(at: url)
    }
}
