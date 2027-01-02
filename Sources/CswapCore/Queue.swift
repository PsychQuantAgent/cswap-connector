import Foundation

/// The accounts that the user uses in turn, with everything that decides what comes next.
/// It is stored after every look, so a restart or a crash loses nothing.
public struct Queue: Codable, Equatable, Sendable {
    /// Raise it when an older version must not touch the file any more.
    static let currentFormat = 2
    /// Without a limit for one of its accounts, a version that knows no limits can use it too.
    static let formatWithoutLimits = 1

    enum State: String, Codable, Sendable { case running, paused, ended }

    struct Rules: Codable, Equatable, Sendable {
        /// Means nothing any more. A version before 0.11 takes a file without it for damaged.
        private(set) var askAt = 80.0
        /// The limit of an account that has none of its own: 40 to 99.9, or 100 for the limit itself.
        /// An account that has used this much is not offered.
        var leaveAt = 98.0
        /// False only in a file of a version before 0.11, whose queue waited for an answer. See `Queue.switchingByItself`.
        var goOnWithoutAnswer = true
        /// From `switch-at`: `leaveAt` was named for one switch and holds at any time, and nothing is asked.
        var exact: Bool?

        var leave: LeaveRule { LeaveRule(percent: leaveAt, exact: exact == true) }
    }

    /// One account, with what the last look saw of it. nil means that cswap did not say.
    struct Entry: Codable, Equatable, Sendable {
        /// Only a missing organization is ever filled in.
        var id: AccountID
        /// The end of the 7-day window, or the time at which it is expected.
        var resetsAt: Date?
        var used7d: Double?
        var used5h: Double?
        var resets5hAt: Date?
        /// False once cswap does not list the account any more.
        var known: Bool? = true
        /// The 7-day usage at the last reminder. The percentages up to here are not told again.
        var askedAt: Double?
        /// The points before the end of this 7-day window that were told.
        var asked: Set<String> = []
        /// The limit of its own at which the user was told that no other account can be taken.
        var toldAt: Double?
        /// Only a new login helps. Otherwise the end of the login, when that is near.
        var needsLogin: Bool?
        var loginEndsAt: Date?
        /// cswap does not use it.
        var isDisabled: Bool?

        init(_ id: AccountID) { self.id = id }

        /// `id` was the email address alone before, and is still read as that.
        private enum CodingKeys: String, CodingKey { case id = "email", resetsAt, used7d, used5h, resets5hAt, known, askedAt, asked, toldAt, needsLogin, loginEndsAt, isDisabled }
    }

    /// Stored before `cswap switch` runs: after a crash, the queue must know its own switch from one by hand.
    /// What is known about its result is in its line of the history.
    struct Attempt: Codable, Equatable, Sendable {
        var from: AccountID, to: AccountID
        let at: Date
        let why: String
        let by: SwitchRecord.Origin
        let toUsed: String
        let limits: LimitErrors
        /// It failed. Until then, a `cswap switch` that this process left behind may still finish.
        var failed: String?
    }

    /// Something to tell the user once. It holds until the user does something about it.
    struct Notice: Codable, Equatable, Sendable {
        let at: Date
        let text: String
        var told = false
    }

    var format = Queue.formatWithoutLimits
    /// Grows with every change, so that a reader can tell two states apart.
    var revision = 0
    /// New after every change by the user, and not after one that the queue makes itself. A yes belongs to one of these.
    var edition: UUID?
    var state = State.running
    /// Goes round once: an account that is left is dropped.
    var once = false
    /// A stored email address fitted more than one account once. Only a new order says which one is meant.
    var isUnclear: Bool?
    /// The end of a `switch-at`.
    var until: Date?
    /// The seconds between looks that a `switch-at` named.
    var every: TimeInterval?
    var rules = Rules()
    var inUse: AccountID
    var inUseSince: Date
    var accounts: [Entry]
    /// The accounts of cswap at the last look, and those of the queue that cswap does not list any more. Only for their names.
    var listed: [ListedAccount]?
    /// When cswap was read last with success.
    var readAt: Date?
    /// When the account in use was last seen in use. cswap can also report no active account.
    var seenAt: Date?
    /// When another account was seen in use than before. A switch from before that explains nothing any more.
    var changedAt: Date?
    /// When a look in the background read it last.
    var lookedAt: Date?
    /// When the switches of the last hour were seen, and always the last one.
    var switches: [Date] = []
    var attempt: Attempt?
    var retry = RetryWait()
    /// Limit errors of the account in use, and up to where the logs were read for them.
    var limitErrors = LimitErrors()
    var logsReadAt: Date?
    /// Errors count from here, and not from `inUseSince`, because the clock went back to before that.
    var errorsSince: Date?
    /// Why it is paused or ended.
    var stopped: Notice?
    /// The reset times changed, and another order would follow them.
    var newOrder: Notice?
    /// When the user was last reminded of a login.
    var loginToldAt: Date?
    /// From `limits.json`, and stored only there.
    var limits: [AccountLimits.Entry] = []

    private enum CodingKeys: String, CodingKey {
        case format, revision, edition, state, once, isUnclear, until, every, rules, inUse, inUseSince, accounts, listed, readAt, seenAt, changedAt, lookedAt
        case switches, attempt, retry, limitErrors, logsReadAt, errorsSince, stopped, newOrder, loginToldAt
    }

    init(_ ids: [AccountID], inUse: AccountID, now: Date) {
        accounts = ids.map(Entry.init)
        self.inUse = inUse
        inUseSince = now
    }

    /// Whether every value is one that a change can set. The code relies on that.
    var isPossible: Bool {
        SwitchAtOptions.accepts(rules.leaveAt) && every.map(SwitchAtOptions.intervals.contains) ?? true
            && !accounts.isEmpty && Set(accounts.map(\.id)).count == accounts.count
    }

    var names: AccountNames { AccountNames(listed ?? []) }
    /// The names that the user knows from this queue, by which they name an account. One that has ended is not looked at any more.
    var shown: AccountNames? { state == .ended ? nil : names }
    func name(_ id: AccountID) -> String { names.name(id) }
    func isInUse(_ entry: Entry) -> Bool { entry.id.isSame(as: inUse) }
    /// The entry of the account in use. nil after a switch by hand to an account that is not in the queue.
    var current: Entry? { index(of: inUse).map { accounts[$0] } }
    /// The weekly reset of an account of cswap, as far as this queue knows it.
    func reset(of id: AccountID) -> Date? { index(of: id).flatMap { accounts[$0].resetsAt } ?? names.listed(id)?.resetsAt }
    /// Set up by `switch-at`, which has its own commands.
    var isSingleSwitch: Bool { rules.exact == true }
    /// Whether launchd has to start looks.
    var needsAgent: Bool { state != .ended && rules.goOnWithoutAnswer }

    /// The text that has to be shown at the next break, whatever the usage is.
    /// A queue that has ended leaves a report for the next session start instead.
    var untold: Notice? { state == .ended ? nil : [stopped, newOrder].compactMap { $0 }.first { !$0.told } }

    /// The first account that can be taken by itself. One that has ended takes none.
    func next(_ now: Date) -> Entry? {
        state == .ended ? nil : accounts.first { !isInUse($0) && obstacle(of: $0, now) == nil }
    }

    /// Why the queue does not offer this account by itself, or nil when it does.
    func obstacle(of entry: Entry, _ now: Date) -> String? {
        entry.obstacle(now, leave(entry, now), skippedUntil: skippedUntil(entry, now), hasLimit: ownLimit(entry, now) != nil)
    }

    // MARK: - Limits of single accounts

    /// When this account is left, and not offered. The only place that says so.
    /// A switch from `switch-at` keeps the percentage that was named for it.
    func leave(_ entry: Entry, _ now: Date) -> LeaveRule {
        guard !isSingleSwitch, let own = ownLimit(entry, now) else { return rules.leave }
        return LeaveRule(percent: own.percent(reset: entry.resetsAt, now), exact: true, fiveHours: rules.leaveAt)
    }

    func ownLimit(_ entry: Entry, _ now: Date) -> AccountLimit? { limits.limit(of: entry.id, reset: entry.resetsAt, now) }

    /// It says only whether the account is offered. While it is in use, its limit holds.
    func skippedUntil(_ entry: Entry, _ now: Date) -> Date? {
        guard !isInUse(entry), let own = limits.of(entry.id)?.current(entry.resetsAt, now), own.isSkipped else { return nil }
        return own.until
    }

    /// Whether it is not offered because of what the user has set for it.
    func isKeptBack(_ entry: Entry, _ now: Date) -> Bool { keptBack(entry, now) != nil }

    /// What the user has set, when that keeps it back. The account itself can have another obstacle too.
    func keptBack(_ entry: Entry, _ now: Date) -> String? {
        if let until = skippedUntil(entry, now) { return Entry.skipped(until, now) }
        guard let own = ownLimit(entry, now)?.percent(reset: entry.resetsAt, now), own < LeaveRule.limit, let used = entry.used7d else { return nil }
        return Entry.limited(used, own)
    }

    /// Whether a version that knows no limits would treat one of the accounts in another way. It can go on with a
    /// `switch-at`, and has to: otherwise its `--cancel` would not find the switch.
    var needsLimits: Bool { !isSingleSwitch && accounts.contains { limitsThen($0) != nil } }

    /// It is stored in the form that a version without limits reads, although it has some by now.
    var isStoredForOlder: Bool { needsLimits && format != Self.currentFormat }

    /// Whether the limit of one of its accounts counts for what it does, also for the target of a `switch-at`.
    var usesLimits: Bool { accounts.contains { limitsThen($0) != nil } }

    /// For what is shown. A queue that has ended does not know whether the week of a limit is over, and offers nothing:
    /// its limits are named below it, by what cswap says.
    var withoutEndedLimits: Queue {
        guard state == .ended else { return self }
        var ended = self
        ended.limits = []
        return ended
    }

    /// Whether a text about where accounts are left has to name their limits.
    var hasOwnLimits: Bool { !isSingleSwitch && accounts.contains { entry in limitsThen(entry).map { $0.always != nil || $0.week != nil } ?? false } }

    /// As of the last look.
    private func limitsThen(_ entry: Entry) -> AccountLimits.Entry? {
        limits.of(entry.id)?.current(entry.resetsAt, readAt ?? inUseSince).flatMap { $0.always == nil && $0.week == nil && !$0.isSkipped ? nil : $0 }
    }

    /// A queue of a version before 0.11 that waited for answers. The user has never agreed that it switches by itself,
    /// so it is paused until they do: `resume` asks them in a dialog.
    var switchingByItself: Queue {
        guard !rules.goOnWithoutAnswer else { return self }
        var new = self
        new.rules.goOnWithoutAnswer = true
        if state == .running {
            new.state = .paused
            new.stopped = Notice(at: readAt ?? inUseSince, text: "this version switches accounts by itself at their limits, and this queue was set to ask you first")
        }
        return new
    }

    /// Where the queue leaves the account in use by itself.
    func leavesAt(_ now: Date) -> String {
        guard let current, !isSingleSwitch, ownLimit(current, now) != nil else { return rules.leave.text }
        return "\(leave(current, now).text) of its week or \(rules.leave.text) of its 5 hours"
    }

    mutating func markTold() {
        if stopped?.told == false { stopped?.told = true } else { newOrder?.told = true }
    }
}

extension Queue.Entry {
    /// Below this, all open sessions would send their conversations again for little quota.
    static let leastLeft = 10.0

    /// The higher of both windows, or nil when nothing is known.
    var used: Double? { [used7d, used5h].compactMap { $0 }.max() }
    /// The stored usage is from before the last reset, so it says nothing any more.
    func hasReset(_ now: Date) -> Bool { resetsAt.map { $0 <= now } ?? false }

    static let atFiveHours = "5-hour limit"

    fileprivate static func skipped(_ until: Date, _ now: Date) -> String { "skipped until \(QueueText.time(until, now: now))" }

    /// nil while enough of the week may still be used.
    fileprivate static func limited(_ used: Double, _ limit: Double) -> String? {
        let text = "its limit of \(AccountsBlock.formatPercent(limit))"
        return used >= limit ? "at \(text)" : limit - used < leastLeft ? "less than \(Int(leastLeft))% may still be used, up to \(text)" : nil
    }

    fileprivate func obstacle(_ now: Date, _ rule: LeaveRule, skippedUntil: Date?, hasLimit: Bool) -> String? {
        if known == false { return "not in cswap any more" }
        if let skippedUntil { return Self.skipped(skippedUntil, now) }
        if needsLogin == true { return Login.needed }
        guard let used7d else { return "usage unknown" }
        if used7d >= LeaveRule.full { return "full" }
        let five = (resets5hAt ?? .distantFuture) > now ? used5h ?? 0 : 0
        if five >= LeaveRule.full { return Self.atFiveHours }
        if 100 - used7d < Self.leastLeft { return "less than \(Int(Self.leastLeft))% left" }
        if let resetsAt, resetsAt <= now + LeaveRule.hour { return "resets within an hour" }
        if hasLimit, let limited = Self.limited(used7d, rule.percent) { return limited }
        if used7d >= rule.takesBelow { return "at \(AccountsBlock.formatPercent(rule.takesBelow)) or more, where it would be left again" }
        if five >= rule.takesFiveHoursBelow { return "at \(AccountsBlock.formatPercent(rule.takesFiveHoursBelow)) or more, where it would be left again" }
        return nil
    }
}

/// One line of `history.jsonl`: for the user, and for the limits on frequent switches, which outlast a queue.
///
/// It is written before `cswap switch` is called and says what is known: `confirmed` when the switch has worked,
/// no `confirmed` while nobody knows. A switch that has certainly failed has no line.
struct SwitchRecord: Codable, Equatable, Sendable {
    enum Origin: String, Codable, Sendable { case answer, queue, switchAt = "switch-at" }
    /// When it was started. With both accounts, this tells one switch from another.
    let at: Date
    let from: AccountID, to: AccountID
    var why: String
    let by: Origin
    /// When cswap reported it, or else when the new account was seen in use. The waits between switches begin here.
    var confirmed: Date?

    static let unknown = "; it is not known whether it worked"
    /// How long a switch with an unknown result can explain that its target is in use.
    static let mayWork: TimeInterval = 600

    /// Whether this switch is the reason when its target is in use now. Every other change is one by hand.
    func explains(_ now: Date) -> Bool { confirmed != nil || now < at + Self.mayWork }

    /// Whether a switch without a known result can still be the reason when its target is in use, after the account from
    /// before was last seen at `seen`. Nobody can say more than that.
    func canBeReason(seen: Date?) -> Bool { seen.map { $0 < at + Self.mayWork } ?? true }

    /// The same switch, which has worked.
    func worked(_ now: Date) -> SwitchRecord {
        guard confirmed == nil else { return self }
        var known = self
        known.confirmed = now
        if known.why.hasSuffix(Self.unknown) { known.why.removeLast(Self.unknown.count) }
        return known
    }

    /// An organization can have been filled in since.
    func isSame(as other: SwitchRecord) -> Bool { from.isSame(as: other.from) && to.isSame(as: other.to) && abs(at.timeIntervalSince(other.at)) < 1 }
}

extension SwitchRecord {
    /// The start of a switch.
    init(_ attempt: Queue.Attempt) {
        self.init(at: attempt.at, from: attempt.from, to: attempt.to, why: attempt.why + Self.unknown, by: attempt.by)
    }
}
