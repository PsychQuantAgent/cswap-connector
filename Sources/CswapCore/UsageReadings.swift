import Foundation

/// The percentages that cswap reported for the account in use, kept so that a change of a
/// percentage can be compared with the use in the logs. Equal readings in a row are one entry.
struct UsageReadings: Codable, Equatable {
    struct Window: Codable, Equatable {
        let pct: Double
        let resetsAt: Date

        /// Reset times of the same window can differ a little between readings.
        func isSameWindow(as other: Window) -> Bool { abs(resetsAt.timeIntervalSince(other.resetsAt)) < 1800 }
    }

    struct Entry: Codable, Equatable {
        let email: String
        let fiveHour: Window?
        let sevenDay: Window?
        /// When these values were first and last read.
        let first: Date
        var last: Date
    }

    static let keep: TimeInterval = 8 * 86400

    private(set) var entries: [Entry] = []

    /// Adds what `accounts` says about the account in use. An unreadable or outdated reading adds nothing.
    func adding(_ accounts: [Account], now: Date) -> UsageReadings {
        guard let account = accounts.first(where: { $0.active == true }), let usage = account.usage,
              account.usageStatus == nil || account.usageStatus == "ok" else { return self }
        func window(_ window: UsageWindow?, _ before: Window?) -> Window? {
            guard let pct = window?.pct, let reset = window?.resetsAt.flatMap(AccountsBlock.parseDate), reset > now else { return nil }
            let read = Window(pct: pct, resetsAt: reset)
            return before.map { $0.isSameWindow(as: read) ? Window(pct: pct, resetsAt: $0.resetsAt) : read } ?? read
        }
        let before = entries.last.flatMap { $0.email == account.email ? $0 : nil }
        let five = window(usage.fiveHour, before?.fiveHour), seven = window(usage.sevenDay, before?.sevenDay)
        guard five != nil || seven != nil else { return self }

        // cswap can serve a reading that is some minutes old.
        let read = max(now - (account.usageAgeSeconds ?? 0), entries.last?.last ?? .distantPast)
        var next = self
        if var same = before, same.fiveHour == five, same.sevenDay == seven {
            same.last = read
            next.entries[next.entries.count - 1] = same
        } else {
            next.entries.append(Entry(email: account.email, fiveHour: five, sevenDay: seven, first: read, last: read))
        }
        next.entries.removeAll { $0.last < now - Self.keep }
        return next
    }
}
