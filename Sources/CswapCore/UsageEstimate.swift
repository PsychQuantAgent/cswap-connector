import Foundation

/// When the account in use reaches 100%, at the current pace of this Mac. For display only: nothing that decides a switch reads it.
struct UsageEstimate: Equatable {
    enum Outcome: Equatable {
        /// The range is the pace plus and minus `UsagePace.rangeErrors` standard errors. `latest` is nil when that end lies after the reset.
        case reaches(Date, earliest: Date, latest: Date?)
        /// `earliest` is set when the fast end of the range still lies before the reset.
        case notBeforeReset(earliest: Date?)
        case full
        case notEnoughData
    }

    struct Window: Equatable {
        let kind: UsageWindowKind
        let outcome: Outcome
    }

    let email: String
    let windows: [Window]
    /// The percentage rose more than the logs of this Mac explain.
    let missesUse: Bool

    /// An older estimate of the pace says nothing about now.
    static let oldestPace: TimeInterval = 15 * 60
    /// Over this time, at least so many percent must be unexplained.
    static let missingPeriod: TimeInterval = 3 * 3600, missingPercent = 2.0

    /// nil when no account is known to be in use.
    static func make(_ readings: UsageReadings, _ log: UsageLog?, now: Date) -> UsageEstimate? {
        guard let entry = readings.entries.last else { return nil }
        let results = UsageWindowKind.allCases.compactMap { kind -> (Window, Bool)? in
            guard let window = kind.window(entry), window.resetsAt > now else { return nil }
            guard window.pct < 100 else { return (Window(kind: kind, outcome: .full), false) }
            guard let log, let until = log.until, now.timeIntervalSince(until) <= oldestPace, let pace = log.pace,
                  let stretch = UsageCalibration.stretches(readings, kind).last,
                  let perPercent = UsageCalibration.unitsPerPercent(readings, log, entry.email, kind)
                    ?? log.calibration[UsageCalibration.key(entry.email, kind)]
            else { return (Window(kind: kind, outcome: .notEnoughData), false) }

            // What was used since the last change is still hidden in the percentage, but it is less than 1%.
            let shown = stretch.changes.last?.at ?? stretch.first
            let pct = window.pct + min(1, log.units(from: shown, to: until) / perPercent)
            let left = max(0, 100 - pct) * perPercent
            let outcome = project(left, pace, from: now, reset: window.resetsAt)
            let recent = stretch.measured(log, since: now - missingPeriod)
            let missing = recent.map { $0.rise - $0.units / perPercent >= missingPercent } ?? false
            return (Window(kind: kind, outcome: outcome), missing)
        }
        guard !results.isEmpty else { return nil }
        return UsageEstimate(email: entry.email, windows: results.map(\.0), missesUse: results.contains(where: \.1))
    }

    private static func project(_ left: Double, _ pace: UsagePace, from now: Date, reset: Date) -> Outcome {
        /// nil when the reset comes first.
        func time(_ rate: Double) -> Date? {
            guard rate > 0, left / rate < reset.timeIntervalSince(now) else { return nil }
            return now + left / rate
        }
        let error = UsagePace.rangeErrors * pace.error
        let earliest = time(pace.rate + error)
        guard let at = time(pace.rate) else { return .notBeforeReset(earliest: earliest) }
        return .reaches(at, earliest: earliest ?? at, latest: time(pace.rate - error))
    }

    // MARK: - Text

    func text(_ time: (Date) -> String) -> String {
        let parts = windows.map { window -> String in
            switch window.outcome {
            case .reaches(let at, let earliest, let latest):
                let range = latest.map { "\(time(earliest)) to \(time($0))" } ?? "\(time(earliest)) at the earliest"
                return "\(window.kind.rawValue) reaches 100% about \(time(at)) (\(range))"
            case .notBeforeReset(nil): return "\(window.kind.rawValue) not before its reset"
            case .notBeforeReset(let earliest?): return "\(window.kind.rawValue) probably not before its reset, \(time(earliest)) at the earliest"
            case .full: return "\(window.kind.rawValue) is full"
            case .notEnoughData: return "\(window.kind.rawValue) not enough data yet"
            }
        }
        let estimated = windows.contains { $0.outcome != .full && $0.outcome != .notEnoughData }
        return "estimate: " + parts.joined(separator: "; ") + (estimated ? ", at the current pace of this Mac" : "")
            + (missesUse ? "; probably too late, because the percentage rose more than the use on this Mac explains" : "")
    }
}
