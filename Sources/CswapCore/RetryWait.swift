import Foundation

/// The growing wait between failed switches. Anthropic can flag accounts that are switched often,
/// so a switch that keeps failing must not be repeated at every read.
struct RetryWait: Codable, Equatable, Sendable {
    /// Minutes after the first failure, the second, and so on; the last one repeats.
    static let minutes = [1, 2, 5, 10]

    private var failures = 0
    private(set) var until: Date?
    /// The user has been told that it keeps failing.
    var told: Bool?

    /// One failure can be over a minute later.
    var keepsFailing: Bool { failures > 1 }

    func blocks(_ now: Date) -> Bool { until.map { now < $0 } ?? false }

    func failing(at date: Date) -> RetryWait {
        var next = self
        next.failures = min(failures, Self.minutes.count) + 1
        return next.counting(from: date)
    }

    /// The same number of failures, with the wait starting at `date`.
    func counting(from date: Date) -> RetryWait {
        guard failures > 0 else { return self }
        var next = self
        next.until = date + Double(Self.minutes[min(failures, Self.minutes.count) - 1]) * 60
        return next
    }
}
