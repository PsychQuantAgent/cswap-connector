import Foundation

/// The estimate's files in the plugin's data directory, and the reading of new log lines.
struct UsageStore: Sendable {
    let root: URL

    private var readingsURL: URL { root.appendingPathComponent("usage-readings.json") }
    private var logURL: URL { root.appendingPathComponent("usage-log.json") }
    private var positionURL: URL { root.appendingPathComponent("usage-log-position.plist") }

    /// One read of the logs stops after this time and goes on in the next.
    static let longestRead: TimeInterval = 60
    /// Of several sessions that start at once, one reads the logs.
    static let shortestPause: TimeInterval = 20

    // MARK: - Percentages

    func readings() -> UsageReadings {
        load(UsageReadings.self, readingsURL) ?? UsageReadings()
    }

    /// Skips the reading when another process holds the file for long; the next one follows soon.
    func add(_ accounts: [Account], now: Date) {
        guard makeRoot() else { return }
        _ = withFileLock(root.appendingPathComponent("usage-readings.lock"), waiting: 0.1) {
            let before = readings()
            let after = before.adding(accounts, now: now)
            if after != before { save(after, readingsURL) }
        }
    }

    // MARK: - Logs

    func log() -> UsageLog? { load(UsageLog.self, logURL) }

    /// Reads what was added to the logs since the last time, and estimates the pace. Does nothing while another process does.
    func update(from folder: SessionLogFolder, now: Date = Date(), longest: TimeInterval = longestRead) {
        guard makeRoot() else { return }
        _ = withFileLock(root.appendingPathComponent("usage-log.lock"), waiting: 0) {
            let stored = log() ?? UsageLog()
            if let until = stored.until, abs(now.timeIntervalSince(until)) < Self.shortestPause { return }
            var log = stored.starting(at: now)
            // Without the log a position is worth nothing, and the other way round.
            let position = log.since == stored.since ? load(UsageLogPosition.self, positionURL) : nil
            if position == nil { log = UsageLog().starting(at: now).with(calibration: stored.calibration) }
            guard let complete = read(folder, &log, position ?? UsageLogPosition(), now: now, longest: longest) else { return }
            if complete {
                log = log.complete(until: now)
                log.pace = UsagePace.now(bins: log.bins())
                log.calibration.merge(UsageCalibration.all(readings(), log)) { $1 }
            }
            save(log, logURL)
        }
    }

    /// Returns whether it got to the end of every file, or nil when there are no logs to read.
    private func read(_ folder: SessionLogFolder, _ log: inout UsageLog, _ position: UsageLogPosition, now: Date, longest: TimeInterval) -> Bool? {
        let oldest = now - UsageLog.firstRead
        guard let paths = folder.files(changedAfter: oldest) else { return nil }
        let deadline = ContinuousClock.now + .seconds(longest)
        let stop = { ContinuousClock.now >= deadline }
        let known = position.fileTable
        var files: [UInt64: SessionLogReader.Position] = [:]
        var requests = position.requestTable
        let reader = SessionLogReader()
        var complete = true
        for path in paths {
            let file = open(path, O_RDONLY | O_CLOEXEC)
            guard file >= 0 else { continue }
            defer { close(file) }
            var info = stat()
            guard fstat(file, &info) == 0 else { continue }
            var start = known[info.st_ino].flatMap { $0.offset <= info.st_size ? $0 : nil }
            if stop() {
                complete = false
                files[info.st_ino] = start
                continue
            }
            start = start ?? .init(offset: SessionLogReader.offset(in: file, size: info.st_size, of: oldest.timeIntervalSince1970))
            files[info.st_ino] = autoreleasepool {
                reader.read(file, from: start!, since: oldest.timeIntervalSince1970, stop: stop) { request in
                    guard requests.updateValue(request.sent, forKey: request.id) == nil else { return }
                    log.add(request.units, at: request.sent)
                }
            }
            if stop() { complete = false }
        }
        requests = requests.filter { $0.value > oldest.timeIntervalSince1970 - SessionLogReader.longestAnswer }
        save(UsageLogPosition(files: files, requests: requests), positionURL)
        return complete
    }

    // MARK: - Files

    private func makeRoot() -> Bool {
        (try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)) != nil
    }

    private func load<T: Decodable>(_ type: T.Type, _ url: URL) -> T? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        return url.pathExtension == "plist" ? try? PropertyListDecoder().decode(type, from: data) : try? JSONDecoder().decode(type, from: data)
    }

    private func save<T: Encodable>(_ value: T, _ url: URL) {
        let plist = PropertyListEncoder()
        plist.outputFormat = .binary
        let data = url.pathExtension == "plist" ? try? plist.encode(value) : try? JSONEncoder().encode(value)
        try? data?.write(to: url, options: .atomic)
    }
}

extension UsageLog {
    func with(calibration: [String: Double]) -> UsageLog {
        var next = self
        next.calibration = calibration
        return next
    }
}
