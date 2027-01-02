import Foundation

/// The resets named by limit errors that Claude Code logged since the account in use was taken. Nothing else of the logs is kept.
public struct LimitErrors: Codable, Equatable, Sendable {
    var weekly: [Date] = []
    /// Of the 5-hour window.
    var session: [Date] = []

    /// The text names a reset to the minute; cswap reports it with seconds, on either side of that minute.
    static let tolerance: TimeInterval = 60
    /// How long ago the clock can have gone back when a look notices it: the longest time between two looks, unless the user has named another one.
    static let unseenClock = LookTimes.far

    /// The resets that errors of this account would name now.
    static func resets(of account: Account?, now: Date) -> LimitErrors {
        func reset(_ path: KeyPath<Usage, UsageWindow?>) -> [Date] {
            // A reset time stays valid when the percentage next to it is stale.
            let window = account?.usage?[keyPath: path] ?? account?.lastGoodUsage?[keyPath: path]
            return [window?.resetsAt.flatMap(AccountsBlock.parseDate)].compactMap { $0 }.filter { $0 > now }
        }
        return LimitErrors(weekly: reset(\.sevenDay), session: reset(\.fiveHour))
    }

    var isEmpty: Bool { weekly.isEmpty && session.isEmpty }

    /// With those of `other`, without the ones whose reset has passed.
    func merging(_ other: LimitErrors, now: Date) -> LimitErrors {
        func merged(_ mine: [Date], _ others: [Date]) -> [Date] {
            Set(mine + others).filter { $0 + Self.tolerance > now }.sorted()
        }
        return LimitErrors(weekly: merged(weekly, other.weekly), session: merged(session, other.session))
    }

    /// Whether one of them belongs to this window of the account: it names its current reset, and the window shows at least 99%.
    /// Both are needed, because two accounts can reset at the same time.
    func stopped(_ account: Account?, _ path: KeyPath<Usage, UsageWindow?>, _ now: Date) -> Bool {
        guard let window = account?.window(path, now), let used = window.used, used >= LeaveRule.full else { return false }
        return (path == \.fiveHour ? session : weekly).contains { abs($0.timeIntervalSince(window.reset)) <= Self.tolerance }
    }
}

extension LimitErrors {
    /// Reads the text of an error logged at `logged`, such as "You've hit your weekly limit · resets Dec 30 at 11am (Asia/Taipei)".
    /// Limits per model and unknown forms give nothing.
    init?(text: String, logged: Date) {
        let form = /You've hit your (weekly|session) limit · resets (?:([A-Z][a-z]{2}) (\d{1,2})(?:, (\d{4}))? at )?(\d{1,2})(?::(\d{2}))?(am|pm) \(([^()]+)\)/
        guard let found = text.prefixMatch(of: form)?.output, let zone = TimeZone(identifier: String(found.8)),
              let hour = Int(found.5), (1...12).contains(hour) else { return nil }
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        var parts = DateComponents(hour: hour % 12 + (found.7 == "pm" ? 12 : 0), minute: found.6.flatMap { Int($0) } ?? 0)
        if let month = found.2 {
            guard let index = Self.months.firstIndex(of: String(month)) else { return nil }
            parts.month = index + 1
            parts.day = found.3.flatMap { Int($0) }
        }
        parts.year = found.4.flatMap { Int($0) }
        // Without a year or a date, it is the next such time after the error.
        let reset = parts.year == nil
            ? calendar.nextDate(after: logged - Self.tolerance, matching: parts, matchingPolicy: .nextTime) : calendar.date(from: parts)
        guard let reset else { return nil }
        self = found.1 == "weekly" ? LimitErrors(weekly: [reset]) : LimitErrors(session: [reset])
    }

    private static let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
}

/// Looks for new limit errors in Claude Code's session logs. Only what switches by itself uses it, and only while an error
/// could make a difference. It remembers in memory how far each file was read; after a restart it starts over.
public final class LimitErrorSearch {
    private let folder: SessionLogFolder
    private let reader = SessionLogReader()
    /// By file number.
    private var readUpTo: [UInt64: Int64] = [:]
    private var lastLook: Date?
    private(set) var looks = 0

    /// Change times are in whole seconds, and a file can change while it is read.
    private static let overlap: TimeInterval = 2

    public convenience init(environment: [String: String]) { self.init(folder: .standard(environment: environment)) }

    init(folder: SessionLogFolder) { self.folder = folder }

    /// The errors logged from `since` on in what was added since the last look. nil when the logs cannot be read.
    func look(since: Date, now: Date) -> LimitErrors? {
        looks += 1
        // The clock can have been set back since. A file that is listed again is read only from where it was read up to.
        if let last = lastLook, last > now { lastLook = nil }
        guard let paths = folder.files(changedAfter: max(since, lastLook.map { $0 - LimitErrors.unseenClock } ?? since) - Self.overlap) else { return nil }
        lastLook = now
        var found = LimitErrors()
        for path in paths {
            let file = open(path, O_RDONLY | O_CLOEXEC)
            guard file >= 0 else { continue }
            defer { close(file) }
            var info = stat()
            guard fstat(file, &info) == 0 else { continue }
            let known = readUpTo[info.st_ino].flatMap { $0 <= info.st_size ? $0 : nil } ?? 0
            let start = max(known, SessionLogReader.offset(in: file, size: info.st_size, of: since.timeIntervalSince1970))
            readUpTo[info.st_ino] = autoreleasepool {
                reader.readLimitErrors(file, from: start) { text, logged in
                    // `logged` is without its fraction of a second.
                    guard logged + 1 > since, let error = LimitErrors(text: text, logged: logged) else { return }
                    found = found.merging(error, now: now)
                }
            }
        }
        return found
    }
}
