import Foundation

/// The queue as a line of accounts: the one in use, those that wait, and below them those that rest.
enum QueueDrawing {
    static let places = 20
    /// Longer lines are broken, or get shorter names.
    static let width = 80
    static let headingReset = "--- Resting, back in the queue after their reset ---", heading = "--- Resting ---"

    static func lines(_ queue: Queue, _ now: Date) -> [String] {
        let whole = lines(queue, now, short: false)
        return whole.allSatisfy { $0.count <= width } ? whole : lines(queue, now, short: true)
    }

    /// One account in the drawing.
    private struct Row {
        var label = "", isInUse = false, number = "", name: String
        /// Beside the name. The parts go on below each other when they do not fit.
        var used = "", parts: [String]
        /// Below that, on the line to the next account.
        var below: [String] = []
    }

    private static func lines(_ queue: Queue, _ now: Date, short: Bool) -> [String] {
        let names = short ? QueueText.shortNames(queue, if: true) : queue.accounts.map { queue.name($0.id) }
        let next = queue.next(now).flatMap { $0.hasReset(now) ? nil : $0.id }
        var line: [Row] = [], rest: [Row] = [], areBackAfterReset = true
        // After a switch by hand.
        if queue.current == nil, queue.state != .ended {
            line.append(Row(label: "In use", isInUse: true, number: number(queue, queue.inUse), name: queue.name(queue.inUse), parts: ["not in the queue"]))
        }
        for (index, entry) in queue.accounts.enumerated() {
            var row = Row(number: number(queue, entry.id), name: names[index], parts: [])
            if queue.rests(entry, now) {
                let back = queue.back(entry, now)
                if back?.isByLimit ?? true { areBackAfterReset = false }
                (row.used, row.parts) = (padded(percent: entry.used7d.map(QueueText.percent) ?? "") + "  ", resting(queue, entry, at: index, back, now))
                rest.append(row)
                continue
            }
            row.isInUse = queue.isInUse(entry)
            row.label = row.isInUse ? named("In use", index, usually: 0) : entry.id == next ? named("Next", index, usually: 1) : ordinal(index)
            row.parts = [week(queue, entry, now)]
            row.below = later(queue, entry, now)
            line.insert(row, at: row.isInUse ? 0 : line.endIndex)
        }
        let columns = Columns(line + rest)
        let drawn = line.enumerated().flatMap { columns.draw($1, isLast: $0 == line.count - 1) }
        return rest.isEmpty ? drawn : drawn + ["", areBackAfterReset ? headingReset : heading] + rest.flatMap { columns.draw($0, isLast: true) }
    }

    // MARK: - Columns

    private struct Columns {
        let label: Int, number: Int, name: Int
        /// Where the number begins, and where the text beside the name does.
        var start: Int { label + 4 }
        var text: Int { start + (number == 0 ? 0 : number + 1) + name + 3 }

        init(_ rows: [Row]) {
            func longest(_ part: (Row) -> String) -> Int { rows.map { part($0).count }.max() ?? 0 }
            (label, number, name) = (longest(\.label), longest(\.number), longest(\.name))
        }

        func draw(_ row: Row, isLast: Bool) -> [String] {
            let number = number == 0 ? "" : padded(row.number, number) + " "
            let head = "\(padded(row.label, label))  \(row.isInUse ? ">" : " ") \(number)\(padded(row.name, name))   \(row.used)"
            let beside = wrapped(row.parts, from: head.count).enumerated().map { ($0 == 0 ? head : padded("", head.count)) + $1 }
            let mark = padded("", start) + (isLast ? " " : "|"), below = wrapped(row.below, from: text).map { padded(mark, text) + $0 }
            return beside + (isLast ? below : (below.isEmpty ? [mark] : below) + [padded("", start) + "v"])
        }

        /// As many parts in a line as fit.
        private func wrapped(_ parts: [String], from column: Int) -> [String] {
            parts.enumerated().reduce(into: [String]()) { lines, part in
                let added = part.element + (part.offset == parts.count - 1 ? "" : ",")
                if let last = lines.last, column + last.count + 1 + added.count <= width { lines[lines.count - 1] = "\(last) \(added)" } else { lines.append(added) }
            }
        }
    }

    private static func padded(_ text: String, _ width: Int) -> String { text + String(repeating: " ", count: max(0, width - text.count)) }
    private static func padded(percent: String) -> String { String(repeating: " ", count: max(0, 4 - percent.count)) + percent }

    /// "1st" for 0. A place is a word, so that it cannot be taken for the number of an account.
    static func ordinal(_ index: Int) -> String {
        let place = index + 1, isTeen = (11...13).contains(place % 100)
        return "\(place)\(isTeen ? "th" : [1: "st", 2: "nd", 3: "rd"][place % 10] ?? "th")"
    }

    /// With the place when it is not the usual one.
    private static func named(_ label: String, _ index: Int, usually: Int) -> String { index == usually ? label : "\(label) (\(ordinal(index)))" }

    /// The number in cswap, which commands take, unless the name has it already.
    private static func number(_ queue: Queue, _ id: AccountID) -> String {
        queue.names.listed(id)?.number.map { queue.name(id).hasSuffix("(account \($0))") ? "" : String($0) } ?? ""
    }

    // MARK: - An account that is in use or waits

    /// 20 places for the week: used, still to be used, `┊` where the account is left, and what stays unused.
    static func bar(used: Double, until: Double) -> String {
        func place(_ percent: Double) -> Int { Int((percent * Double(places) / 100).rounded()) }
        let mark = until < LeaveRule.limit ? min(places - 1, place(until)) : places
        return String((0..<places).map { $0 == mark ? "┊" : $0 < place(used) ? "█" : $0 > mark ? "·" : "░" })
    }

    private static func week(_ queue: Queue, _ entry: Queue.Entry, _ now: Date) -> String {
        if entry.hasReset(now) { return "has reset since then" }
        let until = queue.leavesAt(entry, now)
        guard let used = entry.used7d else { return "usage unknown" + (queue.limitThatCounts(entry, now) == nil ? "" : ", \(left(at: until))") }
        return "\(bar(used: used, until: until)) \(padded(percent: QueueText.percent(used))), \(left(at: until))"
    }

    private static func left(at percent: Double) -> String { percent < LeaveRule.limit ? "until \(QueueText.percent(percent))" : "may be used up" }

    /// What changes later.
    private static func later(_ queue: Queue, _ entry: Queue.Entry, _ now: Date) -> [String] {
        guard !entry.hasReset(now) else { return [] }
        var parts: [String] = []
        if let used = entry.used5h, used >= Queue.Point.late, entry.resets5hAt.map({ $0 > now }) ?? true {
            parts.append("5 hours \(QueueText.percent(used))\(entry.resets5hAt.map { " until \(QueueText.format($0, "HH:mm"))" } ?? "")")
        }
        if let own = queue.limitThatCounts(entry, now) {
            parts += own.rises(reset: entry.resetsAt, now).map { "\($0.to < LeaveRule.limit ? QueueText.percent($0.to) : "used up") from \(QueueText.time($0.at, now: now))" }
            // Without a known reset the steps have no time.
            if entry.resetsAt == nil, own.usual < own.lastDay { parts.append("\(QueueText.percent(own.lastDay)) on its last day") }
            if let all = queue.limits.of(entry.id)?.current(entry.resetsAt, now), all.week != nil {
                parts.append("limit only this week\(all.always.map { ", then \($0.text)" } ?? "")")
            }
        }
        if let reset = entry.resetsAt { parts.append("resets \(QueueText.time(reset, now: now))") }
        return parts
    }

    // MARK: - An account that rests

    /// Why it rests, when it is back, and how far it may be used then.
    private static func resting(_ queue: Queue, _ entry: Queue.Entry, at index: Int, _ back: Queue.Back?, _ now: Date) -> [String] {
        let why = queue.skippedUntil(entry, now) == nil ? queue.obstacle(of: entry, now) : "skipped"
        let time = back.map { "back \(QueueText.time($0.at, now: now)) \($0.isAtItsPlace ? "as \(ordinal(index))" : "at the end")" }
        return [why, time, back?.limit.map(left)].compactMap(\.self)
    }
}

extension Queue {
    /// When an account that is not offered is offered again.
    struct Back: Equatable {
        let at: Date
        /// Otherwise its week has reset, and it goes to the end.
        let isAtItsPlace: Bool
        /// Its limit rises then, and no window resets.
        let isByLimit: Bool
        /// The limit of its own that holds then.
        let limit: Double?
    }

    /// Not offered, and it is known why. An account of which only the usage is unknown waits: it can still be offered.
    func rests(_ entry: Entry, _ now: Date) -> Bool {
        state != .ended && !isInUse(entry) && !entry.hasReset(now) && obstacle(of: entry, now) != nil
            && (entry.used7d != nil || entry.known == false || skippedUntil(entry, now) != nil)
    }

    /// What keeps an account back ends when its 5 hours reset, when its limit rises, or with its week, and `obstacle` says
    /// whether it has. nil when no such time is known.
    func back(_ entry: Entry, _ now: Date) -> Back? {
        guard entry.known != false else { return nil }
        let own = limitThatCounts(entry, now), rises = own?.rises(reset: entry.resetsAt, now) ?? []
        let times = [entry.resets5hAt].compactMap(\.self).map { (at: $0, isByLimit: false) } + rises.map { (at: $0.at, isByLimit: true) }
        if let first = times.filter({ $0.at > now && obstacle(of: entry, $0.at) == nil }).min(by: { $0.at < $1.at }) {
            return Back(at: first.at, isAtItsPlace: true, isByLimit: first.isByLimit, limit: own?.percent(reset: entry.resetsAt, first.at))
        }
        guard let reset = entry.resetsAt ?? skippedUntil(entry, now), reset > now else { return nil }
        return Back(at: reset, isAtItsPlace: false, isByLimit: false, limit: isSingleSwitch ? nil : limits.of(entry.id)?.always?.usual)
    }

    /// The limit of its own, unless a `switch-at` has named the percentage.
    func limitThatCounts(_ entry: Entry, _ now: Date) -> AccountLimit? { isSingleSwitch ? nil : ownLimit(entry, now) }

    /// The percentage of its week at which this account is left. In the last hour what is left would be lost.
    func leavesAt(_ entry: Entry, _ now: Date) -> Double {
        let rule = leave(entry, now), isLastHour = entry.resetsAt.map { $0 > now && $0 <= now + LeaveRule.hour } ?? false
        return isLastHour && !rule.exact ? LeaveRule.limit : rule.percent
    }
}
