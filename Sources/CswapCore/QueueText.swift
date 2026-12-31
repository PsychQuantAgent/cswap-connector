import Foundation

/// Every text about the queue that the user or Claude reads. Times are local.
enum QueueText {
    static let howToBegin = "There is no queue of accounts. Set one with `queue set <account> <account> …` or the tool cswap_queue_change, action set; the account whose week resets first comes first."
    static let sameYes = "the same yes can be given again"

    static func goesOn(_ queue: Queue) -> String { "From now on the queue switches accounts without asking, at \(leaves(queue)). This holds until you change it." }

    // MARK: - What an agreement means

    /// For the user, when an agreement lets the queue switch by itself. nil for a queue that waits for answers.
    private static func byItself(_ queue: Queue) -> String? {
        queue.rules.goOnWithoutAnswer ? "the queue then switches by itself at \(leaves(queue))" : nil
    }

    /// Where the queue leaves its accounts.
    private static func leaves(_ queue: Queue) -> String { queue.rules.leave.text + (queue.hasOwnLimits ? ", or at the limit that an account has of its own" : "") }

    /// For Claude: how an agreement is carried out. One that lets the queue switch by itself goes through the dialog of the tool.
    static func howTo(_ action: String, _ command: String, _ queue: Queue) -> String {
        guard let byItself = byItself(queue) else { return "run \(command)" }
        return "use the tool cswap_queue_change with the action `\(action)`, which asks the user in a dialog, because \(byItself). "
            + "Only if this client cannot show that dialog, run \(command) after the user has seen the order and this percentage and has agreed to both"
    }

    // MARK: - Times

    /// "Fri 14:00" within the next six days, otherwise "Jan 4 14:00".
    static func time(_ date: Date, now: Date) -> String {
        format(date, abs(date.timeIntervalSince(now)) < 6 * 86400 ? "EEE HH:mm" : "MMM d HH:mm")
    }

    static func format(_ date: Date, _ form: String) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = form
        return formatter.string(from: date)
    }

    static func percent(_ value: Double) -> String { AccountsBlock.formatPercent(value) }

    static func left(_ entry: Queue.Entry) -> String { entry.used7d.map { "\(percent(max(0, 100 - $0))) left" } ?? "usage unknown" }

    // MARK: - Limits of single accounts

    /// What the account may still be used, when its own limit leaves less than what is left.
    private static func usable(_ entry: Queue.Entry, _ queue: Queue, _ now: Date) -> Double? {
        guard let own = queue.ownLimit(entry, now)?.percent(reset: entry.resetsAt, now), own < LeaveRule.limit, let used = entry.used7d else { return nil }
        return max(0, own - used)
    }

    /// "60% left", and what of it may be used.
    private static func offers(_ entry: Queue.Entry, _ queue: Queue, _ now: Date) -> String {
        left(entry) + (usable(entry, queue, now).map { ", of which \(percent($0)) may be used" } ?? "")
    }

    /// "limit 85%, 95% from Fri 14:00, only this week", or nil.
    static func limit(of entry: Queue.Entry, _ queue: Queue, _ now: Date) -> String? {
        guard let own = queue.ownLimit(entry, now) else { return nil }
        let rise = own.rises(reset: entry.resetsAt, now).first.map { "\(percent($0.to)) from \(time($0.at, now: now))" }
        // Without a time for the steps they are named without one.
        let later = entry.resetsAt == nil && own.usual < own.lastDay ? "\(percent(own.lastDay)) on its last day" : nil
        let all = queue.limits.of(entry.id)?.current(entry.resetsAt, now)
        let week = all?.week != nil ? "only this week\(all?.always.map { ", then \($0.text)" } ?? "")" : nil
        return (["limit \(percent(own.percent(reset: entry.resetsAt, now)))"] + [rise ?? later, week].compactMap(\.self)).joined(separator: ", ")
    }

    /// After a sentence that says how much was used. `limit` is nil when it was not reached.
    static func ownLimit(_ limit: Double?) -> String { limit.map { ", and its own limit is \(percent($0))" } ?? "" }

    /// The limits of accounts that no line of the queue shows.
    static func outside(_ queue: Queue?, _ limits: [AccountLimits.Entry]) -> [AccountLimits.Entry] {
        guard let queue, queue.state != .ended else { return limits }
        return limits.filter { limit in !queue.accounts.contains { $0.id == limit.account || limit.account.organization == nil && $0.id.isSame(as: limit.account) } }
    }

    /// `limits` without those that have ended. `accounts` is empty when cswap was not read. Then the names are those of the
    /// queue, or from when a limit was set.
    static func limits(_ limits: [AccountLimits.Entry], _ accounts: [Account], outside queue: Queue?, _ now: Date) -> String? {
        let isLive = queue.map { $0.state != .ended } ?? false, names = accounts.isEmpty && isLive ? queue?.names ?? AccountNames([ListedAccount]()) : AccountNames(accounts)
        let each = limits.map { entry -> String in
            let skip = entry.isSkipped ? entry.until.map { "skipped until \(time($0, now: now))" } : nil
            let texts = [entry.always?.text, entry.week.map { "\($0.text) this week" }, skip].compactMap(\.self)
            return "\(names.listed(entry.account) == nil ? entry.name ?? entry.account.email : names.name(entry.account)) \(texts.joined(separator: ", "))"
        }
        let what = isLive ? "Limits of accounts outside the queue" : "Limits of single accounts, which stay"
        return each.isEmpty ? nil : "\(what): \(each.joined(separator: "; "))."
    }

    /// The account in use has reached its own limit, and there is nothing to ask.
    static func stuck(_ queue: Queue, _ entry: Queue.Entry, _ limit: Double, _ now: Date) -> String {
        "\(queue.name(entry.id)) has used \(percent(entry.used7d ?? 0)) of its week\(ownLimit(limit)). \(noOther(queue, now)) It stays in use. You can \(byName(queue, now).map { "name \($0) all the same, or " } ?? "")change a limit."
    }

    /// The accounts that are not offered and can still be named, or nil.
    static func byName(_ queue: Queue, _ now: Date) -> String? {
        let names = queue.canBeNamed(now).map { queue.name($0.id) }
        return names.isEmpty ? nil : names.joined(separator: " or ")
    }

    static func noOther(_ queue: Queue, _ now: Date) -> String {
        let each = queue.accounts.filter { !queue.isInUse($0) }.map { "\(queue.name($0.id)) (\(queue.obstacle(of: $0, now) ?? "free"))" }
        return "No other account of the queue is offered now: \(each.joined(separator: ", "))."
    }

    // MARK: - Reasons, each a sentence for the question

    static func used(_ queue: Queue, _ current: Queue.Entry, _ next: Queue.Entry, _ now: Date) -> String {
        let own = queue.ownLimit(current, now)?.percent(reset: current.resetsAt, now), isAtLimit = own.map { current.used7d ?? 0 >= $0 } ?? false
        return "\(queue.name(current.id)) has used \(percent(current.used7d ?? 0)) of its week\(current.resetsAt.map { ", which resets \(time($0, now: now))" } ?? "")"
            + "\(ownLimit(isAtLimit ? own : nil)). \(comes(queue, next, now))"
    }

    static func usedFiveHours(_ queue: Queue, _ current: Queue.Entry, _ next: Queue.Entry, _ now: Date) -> String {
        "\(queue.name(current.id)) has used \(percent(current.used5h ?? 0)) of its 5 hours\(current.resets5hAt.map { ", which reset \(time($0, now: now))" } ?? ""). \(comes(queue, next, now))"
    }

    static func expiring(_ queue: Queue, _ entry: Queue.Entry, _ current: Queue.Entry, _ now: Date) -> String {
        "\(queue.name(entry.id)) has \(offers(entry, queue, now))\(entry.resetsAt.map { ", which expires \(time($0, now: now))" } ?? ""), before that of \(queue.name(current.id))\(current.resetsAt.map { " (\(time($0, now: now)))" } ?? "")."
    }

    private static func comes(_ queue: Queue, _ next: Queue.Entry, _ now: Date) -> String {
        "Next is \(queue.name(next.id)) with \(offers(next, queue, now))\(next.resetsAt.map { ", which expires \(time($0, now: now))" } ?? "")."
    }

    static func newOrder(from old: [String], to new: [String]) -> String {
        "the weekly resets have changed. By reset the order is now \(new.joined(separator: ", ")); the queue still has \(old.joined(separator: ", "))."
    }

    /// The one line that the user sees at a break. `working` is nil when it is not known.
    static func line(_ text: String, working: Int?, asking: Bool, goesOnAt: String? = nil) -> String {
        guard asking else { return "cswap queue: \(text)" }
        let others = switch working {
        case nil: "It is not known how many other sessions are working."
        case 0?: "No other session is working."
        case 1?: "1 other session is working."
        case let count?: "\(count) other sessions are working."
        }
        return "cswap queue: \(text) \(others) Switch now? Without an answer \(goesOnAt.map { "the queue switches by itself at \($0)" } ?? "the account stays")."
    }

    static func byHand(_ left: String, _ active: String) -> String { "the account in use was changed by hand, from \(left) to \(active)" }

    static func tried(_ attempt: Queue.Attempt, _ name: String) -> String {
        "the switch to \(name) was tried at \(SwitchAt.timestamp(attempt.at)), and it is not known whether it worked; look at `cswap list`"
    }

    static let staysPaused = "The queue stays paused with it."

    static func whichOrder(_ order: String, _ queue: Queue) -> String {
        "\(order) Take the new order or keep the old one?" + (queue.state == .paused ? " \(staysPaused)" : byItself(queue).map { " In the order that you choose, \($0)." } ?? "")
    }

    /// For Claude. An order for a paused queue switches nothing, so nobody is asked about that.
    static func howToOrder(_ command: String, _ queue: Queue) -> String {
        queue.state == .paused ? "run \(command). \(staysPaused)" : "\(howTo("set", command, queue))."
    }

    static func paused(_ why: String, _ queue: Queue) -> String {
        "the queue is paused: \(why). Say `resume` to go on with the account in use now\(byItself(queue).map { "; \($0)" } ?? "")."
    }

    // MARK: - The whole queue

    /// `trouble` is why cswap could not be read, so the usage is that of the last look.
    static func show(_ queue: Queue, _ now: Date, trouble: String? = nil) -> String {
        let queue = queue.withoutEndedLimits
        var lines = [heading(queue, now, trouble)]
        let next = queue.next(now).flatMap { $0.hasReset(now) ? nil : $0.id }
        let names = queue.accounts.map { queue.name($0.id) }, width = names.map(\.count).max() ?? 0
        for (index, entry) in queue.accounts.enumerated() {
            let mark = queue.isInUse(entry) ? ">" : " "
            let name = names[index].padding(toLength: width, withPad: " ", startingAt: 0)
            lines.append("\(mark) \(index + 1). \(name)  \(details(entry, queue, now, isNext: entry.id == next))")
        }
        if queue.current == nil, queue.state != .ended { lines.append("  In use is \(queue.name(queue.inUse)), which is not in the queue.") }
        if let order = queue.newOrder { lines.append("New order? \(capitalized(order.text)) Set the order that you want.") }
        if let question = queue.question { lines.append("Open question since \(time(question.at, now: now)): \(question.text)") }
        if queue.state == .running, let points = nextQuestion(queue, now) { lines.append("Next question: \(points)") }
        lines.append("Rules: \(rules(queue))")
        if let attempt = queue.attempt?.failed { lines.append("The last switch failed and is tried again: \(attempt)") }
        return lines.joined(separator: "\n")
    }

    static func heading(_ queue: Queue, _ now: Date, _ trouble: String?) -> String {
        var text = switch queue.state {
        case .running: queue.rules.goOnWithoutAnswer ? "Queue: running, switches without asking." : "Queue: running, switches only after your answer."
        case .paused: "Queue: PAUSED since \(time(queue.stopped?.at ?? now, now: now)), because \(queue.stopped?.text ?? "it was stopped")."
        case .ended: "Queue: ended \(time(queue.stopped?.at ?? now, now: now)). \(capitalized(queue.stopped?.text ?? "It was stopped."))"
        }
        if queue.once, queue.state != .ended { text += " It goes round once." }
        guard queue.state != .ended else { return text }
        guard let readAt = queue.readAt else { return text + (trouble.map { " The usage is unknown: \($0)." } ?? "") }
        text += " Usage as of \(now.timeIntervalSince(readAt) < 12 * 3600 ? format(readAt, "HH:mm") : time(readAt, now: now))"
        return text + (trouble.map { "; it cannot be read now: \($0)." } ?? ".")
    }

    private static func details(_ entry: Queue.Entry, _ queue: Queue, _ now: Date, isNext: Bool) -> String {
        // A command takes this number, and never the place in front of the name.
        let number = queue.names.listed(entry.id)?.number.map { "account \($0)" }
        var parts = [number].compactMap(\.self).filter { !queue.name(entry.id).hasSuffix("(\($0))") }
        if queue.isInUse(entry) { parts.append("in use") }
        if entry.hasReset(now) {
            parts.append("has reset since then")
            return parts.joined(separator: "  ")
        }
        parts.append(left(entry))
        if let reset = entry.resetsAt { parts.append("resets \(time(reset, now: now))") }
        if let limit = limit(of: entry, queue, now) { parts.append(limit) }
        if let used = entry.used5h, used >= Queue.Point.late, entry.resets5hAt.map({ $0 > now }) ?? true {
            parts.append("5 hours \(percent(used))\(entry.resets5hAt.map { " until \(format($0, "HH:mm"))" } ?? "")")
        }
        if isNext { parts.append("<- next") }
        if !queue.isInUse(entry), let why = queue.obstacle(of: entry, now), entry.used7d != nil || entry.known == false || queue.skippedUntil(entry, now) != nil { parts.append("passed over: \(why)") }
        return parts.joined(separator: "  ")
    }

    static func rules(_ queue: Queue) -> String {
        if queue.isSingleSwitch { return "one switch at \(queue.rules.leave.text), set up with switch-at; it asks nothing." }
        let points = queue.asksAt(nil, queue.inUseSince).map(percent), week = points.isEmpty ? "" : "at \(points.count > 1 ? points.dropLast().joined(separator: ", ") + " and " : "")\(points.last!), and "
        let asks = "asks \(week)2 days, 1 day and 12 hours before other quota expires"
        return asks + (queue.rules.goOnWithoutAnswer
            ? "; without an answer it switches at \(leaves(queue))."
            : "; without an answer the account stays." + (queue.hasOwnLimits ? " For an account with a limit of its own, that limit counts in place of \(percent(queue.rules.leaveAt))." : ""))
    }

    /// What will be asked next, as far as the times and percentages say.
    private static func nextQuestion(_ queue: Queue, _ now: Date) -> String? {
        guard !queue.isSingleSwitch, let current = queue.current else { return nil }
        var points: [String] = []
        if let point = queue.asksAt(current, now).first(where: { $0 > current.askedAt ?? 0 }) { points.append("\(queue.name(current.id)) \(current.used7d ?? 0 >= point && queue.next(now) == nil ? "as soon as another account is offered" : "at \(percent(point))")") }
        if let limit = current.resetsAt {
            let times = queue.accounts.filter { !queue.isInUse($0) && ($0.resetsAt ?? limit) + Queue.sameReset < limit }.compactMap { entry -> (Date, String)? in
                let point = Queue.Point.expiring.first { point in
                    let then = entry.resetsAt! - point.hours * 3600
                    return then > now && !entry.asked.contains(point.name) && !queue.isKeptBack(entry, then)
                }
                return point.map { (entry.resetsAt! - $0.hours * 3600, "\(queue.name(entry.id)) \($0.name) before its reset (\(time(entry.resetsAt! - $0.hours * 3600, now: now)))") }
            }
            if let first = times.min(by: { $0.0 < $1.0 }) { points.append(first.1) }
        }
        return points.isEmpty ? nil : points.joined(separator: ", or ")
    }

    static func tooEarly(_ earliest: Date) -> String {
        "the last switch was less than 3 minutes ago, and frequent switching can get accounts flagged; it is possible from \(format(earliest.roundedUp, "HH:mm"))"
    }

    static func lastSwitches(_ records: [SwitchRecord], _ names: AccountNames, _ now: Date) -> String? {
        guard !records.isEmpty else { return nil }
        return "Last switches: " + records.map { "\(time($0.at, now: now)) \(names.name($0.from)) -> \(names.name($0.to))\($0.confirmed == nil ? " (result not known)" : "")" }.joined(separator: "; ")
    }

    static func capitalized(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    // MARK: - The dialog

    /// What the user has to confirm, or nil when the queue can do no more by itself after the change than before.
    static func agreement(from before: Queue?, to after: Queue?, _ now: Date = Date()) -> String? {
        // A limit does not change where a `switch-at` leaves its account.
        guard let after, after.needsAgent, !after.isSingleSwitch, allowsMore(after, than: before, now) else { return nil }
        let leaves = after.rules.leaveAt < LeaveRule.limit ? percent(after.rules.leaveAt) : "the limit"
        let limits = after.accounts.map { limitInDialog($0, after, now) }, hasLimits = after.hasOwnLimits
        let question = hasLimits ? "Let the queue switch accounts without asking you, at \(leaves) or the limits below?" : "Let the queue switch accounts on this Mac without asking you, at \(leaves)?"
        if let (entry, old) = onlyLimit(from: before, to: after, now) {
            let others = zip(zip(shortNames(after, if: true), after.accounts), limits).filter { $0.0.1.id != entry.id }.compactMap { one, limit in limit.map { "\(one.0) \($0)" } }
            let all = "The rest stays: \(others.joined(separator: ", "))."
            return """
                \(question)
                \(after.name(entry.id)): \(limitInDialog(entry, after, now) ?? "no limit of its own"). Before: \(old ?? "no limit of its own")
                \(others.isEmpty ? "The order and the rest stay." : all.count <= 76 ? all : "The limits of \(others.count == 1 ? "1 other account" : "\(others.count) other accounts") stay.") This holds until you change it.
                """
        }
        let names = zip(shortNames(after, if: limits.contains { $0 != nil }), zip(after.accounts, limits)).map { name, account in
            name + (after.isInUse(account.0) ? " (in use)" : "") + (account.1.map { " \($0)" } ?? "")
        }
        // Claude Code shows three lines and cuts each at the width of the window, so what matters most comes first.
        let half = names.count > 3 || names.joined(separator: ", ").count > 76 ? (names.count + 1) / 2 : names.count
        let order = names[half...].joined(separator: ", ")
        return """
            \(question)
            Order: \(names[..<half].joined(separator: ", "))\(order.isEmpty ? "" : ",")
            \(order.isEmpty ? "All Claude Code sessions change with it. This holds until you change it." : order)
            """
    }

    /// The one account whose limit is all that the change is about, and what it had before.
    private static func onlyLimit(from before: Queue?, to after: Queue, _ now: Date) -> (Queue.Entry, String?)? {
        guard let before, before.needsAgent, before.state == .running, before.rules == after.rules, before.once == after.once,
              before.accounts.map(\.id) == after.accounts.map(\.id) else { return nil }
        let changed = zip(before.accounts, after.accounts).filter { limitInDialog($0, before, now) != limitInDialog($1, after, now) }
        return changed.count == 1 ? (changed[0].1, limitInDialog(changed[0].0, before, now)) : nil
    }

    private static func limitInDialog(_ entry: Queue.Entry, _ queue: Queue, _ now: Date) -> String? {
        guard let own = queue.limits.of(entry.id)?.current(entry.resetsAt, now) else { return nil }
        // After this week the lasting one holds, and no dialog comes then.
        let limit = own.week.map { "\($0.text) this week, then \(own.always?.text ?? percent(queue.rules.leaveAt))" } ?? own.always?.text
        return [own.isSkipped ? "skipped" : nil, limit].compactMap(\.self).joined(separator: " ")
    }

    /// With the limits there is no room for whole addresses, so only what tells an account from the others of cswap.
    private static func shortNames(_ queue: Queue, if isLong: Bool) -> [String] {
        func local(_ email: String) -> Substring { email.prefix { $0 != "@" } }
        let all = Set(queue.names.all.map(\.id.email) + queue.accounts.map(\.id.email))
        return queue.accounts.map { entry in
            let whole = queue.name(entry.id), part = local(entry.id.email)
            return isLong && all.filter { local($0) == part }.count == 1 ? String(part) + whole.dropFirst(entry.id.email.count) : whole
        }
    }

    /// `after` is set to go on without an answer. Both come from the same look, so what the queue itself has moved
    /// after a reset is the same in both, and is no new order.
    private static func allowsMore(_ after: Queue, than before: Queue?, _ now: Date) -> Bool {
        guard let before, before.needsAgent else { return true }
        // A paused queue switches nothing. `resume` asks.
        guard after.state == .running else { return false }
        var left = before.accounts.map(\.id)[...]
        let isPart = after.accounts.allSatisfy { entry in
            guard let index = left.firstIndex(of: entry.id) else { return false }
            left = left[(index + 1)...]
            return true
        }
        return before.state != .running || !isPart || changesLimits(from: before, to: after, now) || after.rules.leaveAt < before.rules.leaveAt || (before.once && !after.once)
    }

    /// Also a lower one, because the queue switches earlier with it. An account that is only skipped now changes nothing that
    /// the user has not agreed to: the ones after it are in the same order.
    private static func changesLimits(from before: Queue, to after: Queue, _ now: Date) -> Bool {
        after.accounts.contains { entry in
            let (old, new) = (before.limits.of(entry.id)?.current(entry.resetsAt, now), after.limits.of(entry.id)?.current(entry.resetsAt, now))
            return old?.always != new?.always || old?.week != new?.week || old?.isSkipped == true && new?.isSkipped != true
        }
    }

    // MARK: - JSON for the tools

    static func json(_ queue: Queue, _ now: Date, trouble: String?, last: [SwitchRecord], otherLimits: String? = nil) -> String {
        let queue = queue.withoutEndedLimits
        func some(_ value: Any?) -> Any { value ?? NSNull() }
        func time(_ date: Date?) -> Any { some(date.map(SwitchAt.timestamp)) }
        let accounts: [[String: Any]] = queue.accounts.enumerated().map { index, entry in
            let listed = queue.names.listed(entry.id)
            return ["position": index + 1, "account": queue.name(entry.id), "number": some(listed?.number), "plan": some(listed?.plan), "inUse": queue.isInUse(entry), "used7d": some(entry.hasReset(now) ? nil : entry.used7d), "used5h": some(entry.used5h),
             "resets7dAt": time(entry.resetsAt), "resets5hAt": time(entry.resets5hAt),
             "limit": some(limitJSON(entry, queue, now)), "skippedUntil": time(queue.skippedUntil(entry, now)),
             "passedOver": some(queue.isInUse(entry) ? nil : queue.obstacle(of: entry, now))] as [String: Any]
        }
        return jsonString([
            "accounts": accounts, "state": queue.state.rawValue, "why": some(queue.stopped?.text), "once": queue.once,
            "inUse": queue.name(queue.inUse), "next": some(queue.next(now).flatMap { $0.hasReset(now) ? nil : queue.name($0.id) }), "usageReadAt": time(queue.readAt), "usageNotNewerBecause": some(trouble),
            "otherLimits": some(otherLimits), "question": some(queue.question?.text), "newOrder": some(queue.newOrder?.text),
            "rules": ["askAt": queue.rules.askAt, "leaveAt": queue.rules.leaveAt, "goOnWithoutAnswer": queue.rules.goOnWithoutAnswer] as [String: Any],
            "switchesInTheLastHour": queue.switches.filter { $0 > now - 3600 }.count,
            "lastSwitches": last.map { ["at": time($0.at), "from": queue.name($0.from), "to": queue.name($0.to)] },
        ] as [String: Any])
    }
    private static func limitJSON(_ entry: Queue.Entry, _ queue: Queue, _ now: Date) -> [String: Any]? {
        guard let own = queue.ownLimit(entry, now) else { return nil }
        let rise = own.rises(reset: entry.resetsAt, now).first
        let all = queue.limits.of(entry.id)?.current(entry.resetsAt, now), lasting = all?.week == nil ? nil : all?.always
        return ["now": own.percent(reset: entry.resetsAt, now), "usual": own.usual, "lastDay": own.lastDay, "lastHour": own.lastHour,
                "onlyThisWeek": all?.week != nil,
                "afterThisWeek": lasting.map { ["usual": $0.usual, "lastDay": $0.lastDay, "lastHour": $0.lastHour] } ?? NSNull(),
                "mayStillBeUsed": usable(entry, queue, now) ?? entry.used7d.map { max(0, 100 - $0) } ?? NSNull(),
                "risesAt": rise.map { SwitchAt.timestamp($0.at) } ?? NSNull(), "risesTo": rise?.to ?? NSNull()] as [String: Any]
    }
}
