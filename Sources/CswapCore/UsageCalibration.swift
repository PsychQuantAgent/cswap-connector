import Foundation

/// The windows the estimate covers. Per-model windows are not counted, as in `switch-at`.
enum UsageWindowKind: String, CaseIterable {
    case fiveHour = "5h", sevenDay = "7d"

    func window(_ entry: UsageReadings.Entry) -> UsageReadings.Window? {
        self == .fiveHour ? entry.fiveHour : entry.sevenDay
    }
}

/// How many units equal 1% of a window, from the use between changes of the percentage.
enum UsageCalibration {
    /// A percentage that has just changed is known exactly; between changes it hides up to 1%.
    struct Change: Equatable {
        let pct: Double
        /// Between the last reading before the change and the first one after it.
        let at: Date
    }

    /// Consecutive readings of one window of one account that stayed in use.
    struct Stretch {
        let account: AccountID
        var window: UsageReadings.Window
        var changes: [Change] = []
        let first: Date
        var last: Date

        /// The use and the rise between the first and the last change since `start`.
        func measured(_ log: UsageLog, since start: Date = .distantPast) -> (units: Double, rise: Double)? {
            guard let until = log.until else { return nil }
            let usable = changes.filter { $0.at >= max(start, log.since) && $0.at <= until }
            guard let first = usable.first, let last = usable.last, last.pct > first.pct else { return nil }
            return (log.units(from: first.at, to: last.at), last.pct - first.pct)
        }
    }

    static func key(_ account: AccountID, _ kind: UsageWindowKind) -> String { "\(account.stored) \(kind.rawValue)" }

    static func stretches(_ readings: UsageReadings, _ kind: UsageWindowKind) -> [Stretch] {
        var all: [Stretch] = []
        var previous: UsageReadings.Entry?
        for entry in readings.entries {
            defer { previous = entry }
            guard let window = kind.window(entry) else { continue }
            if var current = all.last, let before = previous, before.id == entry.id, kind.window(before) != nil,
               window.isSameWindow(as: current.window), window.pct >= current.window.pct {
                if window.pct > current.window.pct {
                    current.changes.append(Change(pct: window.pct, at: before.last + entry.first.timeIntervalSince(before.last) / 2))
                }
                current.window = window
                current.last = entry.last
                all[all.count - 1] = current
            } else {
                // Another account, a reset, or a correction: what was before says nothing about what comes now.
                all.append(Stretch(account: entry.id, window: window, first: entry.first, last: entry.last))
            }
        }
        return all
    }

    /// Units per 1%, or nil when the percentage did not change twice in any stretch.
    static func unitsPerPercent(_ readings: UsageReadings, _ log: UsageLog, _ account: AccountID, _ kind: UsageWindowKind) -> Double? {
        let measured = stretches(readings, kind).filter { $0.account == account }.compactMap { $0.measured(log) }
        let units = measured.map(\.units).reduce(0, +), rise = measured.map(\.rise).reduce(0, +)
        return units > 0 && rise > 0 ? units / rise : nil
    }

    static func all(_ readings: UsageReadings, _ log: UsageLog) -> [String: Double] {
        var all: [String: Double] = [:]
        for account in Set(readings.entries.map(\.id)) {
            for kind in UsageWindowKind.allCases {
                all[key(account, kind)] = unitsPerPercent(readings, log, account, kind)
            }
        }
        return all
    }
}
