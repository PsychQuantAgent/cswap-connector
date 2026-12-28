import Foundation

/// What the session logs of this Mac say about its use, without any of their content.
struct UsageLog: Codable, Equatable {
    /// Units per minute since 1970. Minutes without requests are left out.
    private(set) var minutes: [Int: Double] = [:]
    /// Every request between these two times is counted. `until` is nil until the logs were read once.
    private(set) var since = Date.distantFuture
    private(set) var until: Date?
    var pace: UsagePace?
    /// The last units per 1%, by account and window, for when the current readings say nothing yet.
    var calibration: [String: Double] = [:]

    /// How far back the logs are read at first, and after a longer pause.
    static let firstRead: TimeInterval = 48 * 3600
    static let keep: TimeInterval = 8 * 86400

    func units(from start: Date, to end: Date) -> Double {
        let from = start.timeIntervalSince1970 / 60, to = end.timeIntervalSince1970 / 60
        return minutes.reduce(0) { sum, minute in
            sum + minute.value * max(0, min(to, Double(minute.key + 1)) - max(from, Double(minute.key)))
        }
    }

    /// Use per bin of the pace estimate, oldest first. The last bin ends with the last full minute before `until`:
    /// a minute that has just begun would make the pace look lower.
    func bins() -> [Double] {
        guard let until else { return [] }
        let end = Int(until.timeIntervalSince1970 / 60), width = UsagePace.binMinutes
        let count = min(UsagePace.historyHours * 60, end - Int(since.timeIntervalSince1970 / 60)) / width
        guard count > 0 else { return [] }
        return (0..<count).map { bin in
            let start = end - (count - bin) * width
            return (start..<start + width).reduce(0) { $0 + (minutes[$1] ?? 0) }
        }
    }

    // MARK: - Changes

    /// Ready for a read that starts at `now`. After a pause longer than one read covers, the older use is dropped.
    func starting(at now: Date) -> UsageLog {
        if let until, until > now - Self.firstRead { return self }
        if until == nil, since > now - Self.firstRead * 2, since < now { return self }
        var next = self
        next.minutes = [:]
        next.since = now - Self.firstRead
        next.until = nil
        next.pace = nil
        return next
    }

    mutating func add(_ units: Double, at time: Double) {
        minutes[Int(time / 60), default: 0] += units
    }

    func complete(until now: Date) -> UsageLog {
        var next = self
        next.until = now
        next.since = max(since, now - Self.keep)
        let oldest = Int(next.since.timeIntervalSince1970 / 60)
        next.minutes = minutes.filter { $0.key >= oldest }
        return next
    }
}

/// Where the last read of each log stopped, and which requests were counted. Only the reader uses it.
/// Files are known by their number in the file system, because their paths contain project names.
struct UsageLogPosition: Codable {
    private var files = Data(), requests = Data()

    struct File {
        let number: UInt64
        let position: SessionLogReader.Position
    }
    struct Request {
        let id: UInt64
        let sent: Double
    }

    init() {}

    init(files: [UInt64: SessionLogReader.Position], requests: [UInt64: Double]) {
        self.files = files.map { File(number: $0, position: $1) }.withUnsafeBytes { Data($0) }
        self.requests = requests.map { Request(id: $0, sent: $1) }.withUnsafeBytes { Data($0) }
    }

    var fileTable: [UInt64: SessionLogReader.Position] {
        Dictionary(Self.items(files, of: File.self).map { ($0.number, $0.position) }) { $1 }
    }
    var requestTable: [UInt64: Double] {
        Dictionary(Self.items(requests, of: Request.self).map { ($0.id, $0.sent) }) { $1 }
    }

    private static func items<T>(_ data: Data, of type: T.Type) -> [T] {
        let size = MemoryLayout<T>.stride
        return data.withUnsafeBytes { bytes in (0..<bytes.count / size).map { bytes.loadUnaligned(fromByteOffset: $0 * size, as: T.self) } }
    }
}
