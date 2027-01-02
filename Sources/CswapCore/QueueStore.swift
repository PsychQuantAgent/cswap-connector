import Foundation

/// The files of the queue in the Claude config folder, which outlives the plugin and its versions.
///
/// `next-look` is an empty file whose date is the time of the next look. The wrapper compares it with `now`,
/// so that an ordinary end of an answer starts no program. It exists only while there is something to look for.
public struct QueueStore: Sendable {
    public enum Content: Equatable, Sendable {
        case none
        case queue(Queue)
        /// The reason. Such a file is never written, only set aside by `stop`.
        case unreadable(String)
    }

    let folder: URL

    init(folder: URL) { self.folder = folder }

    /// `CLAUDE_CONFIG_DIR` moves everything of Claude Code, also the login that cswap changes.
    public init(environment: [String: String]) {
        let config = environment["CLAUDE_CONFIG_DIR"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        self.init(folder: (config ?? homeDirectory(environment).appendingPathComponent(".claude")).appendingPathComponent(".cswap"))
    }

    var file: URL { folder.appendingPathComponent("queue.json") }
    /// What the user has set for single accounts, and what the last change replaced. It stays when the queue ends.
    var limitsFile: URL { folder.appendingPathComponent("limits.json") }
    var history: URL { folder.appendingPathComponent("history.jsonl") }
    var nextLook: URL { folder.appendingPathComponent("next-look") }
    /// The same for a queue that a version without limits cannot read: that one would take `next-look` away, and no
    /// session would look again.
    var nextLookWithLimits: URL { folder.appendingPathComponent("next-look-2") }
    private var nextLooks: [URL] { [nextLookWithLimits, nextLook] }
    private var lock: URL { folder.appendingPathComponent("lock") }

    // MARK: - Reading

    /// Needs no lock, because the file is only ever replaced as a whole.
    /// A queue without the limits that the user has set would switch at another percentage, so both have to be readable.
    public func read() -> Content {
        switch (readQueue(), readLimits()) {
        case (.failure(let error), _), (_, .failure(let error)): return .unreadable(error.why)
        case (.success(nil), _): return .none
        case (.success(var queue?), .success(let limits)):
            queue.limits = limits.accounts
            return .queue(queue)
        }
    }

    struct Unreadable: Error, Equatable { let why: String }
    private struct Header: Decodable { let format: Int }

    func readLimits() -> Result<AccountLimits, Unreadable> {
        let stored: Result<AccountLimits?, Unreadable> = read(limitsFile, upTo: AccountLimits.currentFormat, isPossible: \.isPossible)
        return stored.map { ($0 ?? AccountLimits()).switchingByItself }
    }

    /// Without the limits, for what must work when only these cannot be read.
    func readQueue() -> Result<Queue?, Unreadable> {
        let stored: Result<Queue?, Unreadable> = read(file, upTo: Queue.currentFormat, isPossible: \.isPossible)
        return stored.map { $0?.switchingByItself }
    }

    /// nil when there is no such file.
    private func read<Value: Decodable>(_ file: URL, upTo newest: Int, isPossible: (Value) -> Bool) -> Result<Value?, Unreadable> {
        func no(_ why: String) -> Result<Value?, Unreadable> { .failure(Unreadable(why: "\(file.path) \(why)")) }
        guard let data = try? Data(contentsOf: file) else { return FileManager.default.fileExists(atPath: file.path) ? no("cannot be opened") : .success(nil) }
        guard let header = try? Self.decoder.decode(Header.self, from: data) else { return no("is damaged") }
        guard header.format <= newest else { return no("was written by a newer version of the plugin") }
        guard let value = try? Self.decoder.decode(Value.self, from: data), isPossible(value) else { return no("is damaged") }
        return .success(value)
    }

    var queue: Queue? {
        if case .queue(let queue) = read() { return queue }
        return nil
    }

    /// The switches that still count against frequent switching, whichever queue or `switch-at` made them.
    func recentSwitches(_ now: Date) -> [Date] {
        lastSwitches(Queue.pauseAfter.switches).map { $0.confirmed ?? $0.at }.filter { $0 > now - Queue.pauseAfter.time }
    }

    /// The time before which nothing may switch, or nil.
    func earliestSwitch(_ now: Date) -> Date? {
        recentSwitches(now).max().map { $0 + Queue.betweenSwitches }.flatMap { $0 > now ? $0 : nil }
    }

    /// How often `cswap switch` was run between these accounts since `start`, within the last hour, without anybody knowing the result.
    /// Each of these can have worked, so they count as switches do. One that has certainly failed has no line.
    func unknownAttempts(from: AccountID, to: AccountID, since start: Date, _ now: Date) -> Int {
        // The file keeps whole seconds.
        lastSwitches(.max).filter { $0.confirmed == nil && $0.from.isSame(as: from) && $0.to.isSame(as: to) && $0.at > start - 1 && $0.at > now - Queue.pauseAfter.time }.count
    }

    /// The line of this switch in the history, or nil when it has certainly failed.
    func line(of attempt: Queue.Attempt?) -> SwitchRecord? {
        attempt.flatMap { attempt in lastSwitches(.max).last(where: SwitchRecord(attempt).isSame) }
    }

    /// Whether the switch that this queue has started can have worked without the queue knowing it.
    func isOpen(_ queue: Queue, _ now: Date) -> Bool { line(of: queue.attempt)?.explains(now) == true }

    // MARK: - Writing, only with the lock

    /// Runs `body` while no other process changes the queue. nil when it is still held after `seconds`.
    /// Without a folder there is no queue, and only `creating` makes one.
    func withLock<T>(waiting seconds: TimeInterval, creating: Bool = false, _ body: () -> T) -> T? {
        if creating, !makeFolder() { return nil }
        return withFileLock(lock, waiting: seconds, body)
    }

    private func makeFolder() -> Bool {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        return FileManager.default.fileExists(atPath: folder.path)
    }

    /// Returns nil, or why the queue is not stored.
    @discardableResult
    func save(_ queue: Queue) -> String? {
        var next = queue
        next.revision &+= 1
        next.format = next.needsLimits ? Queue.currentFormat : Queue.formatWithoutLimits
        do { return try replace(file, with: Self.encoder.encode(next)) } catch { return error.localizedDescription }
    }

    /// Returns nil, or why the limits are as before.
    func save(_ limits: AccountLimits) -> String? {
        do { return try replace(limitsFile, with: Self.encoder.encode(limits)) } catch { return error.localizedDescription }
    }

    /// As a whole, so that a reader or a crash never meets half of it. Returns nil, or why it is as before.
    private func replace(_ file: URL, with data: Data) throws -> String? {
        let new = folder.appendingPathComponent("queue-\(UUID().uuidString).new")
        defer { try? FileManager.default.removeItem(at: new) }
        try writePrivate(data, to: new)
        return rename(new.path, file.path) == 0 ? nil : String(cString: strerror(errno))
    }

    /// Created with its mode, so that it is never readable for others, not even for a moment.
    private func writePrivate(_ data: Data, to url: URL) throws {
        let descriptor = open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
    }

    /// Writes `record` at the end of the history, or in place of `old`. Without a record, `old` is only removed.
    /// Returns nil, or why the history is as before.
    @discardableResult
    func put(_ record: SwitchRecord?, inPlaceOf old: SwitchRecord? = nil) -> String? {
        let encoder = Self.encoder
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        do {
            var lines = FileManager.default.fileExists(atPath: history.path) ? try historyLines() : []
            let place = old.flatMap { old in lines.lastIndex { Self.record($0)?.isSame(as: old) == true } } ?? lines.count
            let new = try record.map { try String(decoding: encoder.encode($0), as: UTF8.self) }
            lines.replaceSubrange(place..<min(place + 1, lines.count), with: [new].compactMap(\.self))
            return try replace(history, with: Data(lines.map { $0 + "\n" }.joined().utf8))
        } catch {
            return error.localizedDescription
        }
    }

    private func historyLines() throws -> [String] {
        try String(decoding: Data(contentsOf: history), as: UTF8.self).split(separator: "\n").map(String.init)
    }

    private static func record(_ line: String) -> SwitchRecord? { try? decoder.decode(SwitchRecord.self, from: Data(line.utf8)) }

    /// The newest last.
    func lastSwitches(_ count: Int) -> [SwitchRecord] { ((try? historyLines()) ?? []).suffix(count).compactMap(Self.record) }

    /// Without a time there is nothing to look for.
    func setNextLook(_ time: Date?) {
        guard let time else { return nextLooks.forEach { unlink($0.path) } }
        let isNew = (try? readQueue().get())??.format == Queue.currentFormat
        let (file, other) = isNew ? (nextLookWithLimits, nextLook) : (nextLook, nextLookWithLimits)
        unlink(other.path)
        let descriptor = open(file.path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return }
        close(descriptor)
        try? FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: file.path)
    }

    /// The program checks again what the wrapper has checked: another session may have looked in the meantime.
    func isDue(_ now: Date) -> Bool {
        nextLooks.contains { file in
            let date = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
            return date.map { $0 <= now } ?? false
        }
    }

    var hasNextLook: Bool { nextLooks.contains { FileManager.default.fileExists(atPath: $0.path) } }

    /// Of several processes, one gets true.
    func claimNextLook() -> Bool { nextLooks.map { unlink($0.path) == 0 }.contains(true) }

    /// Returns whether the queue is gone.
    func remove() -> Bool {
        guard unlink(file.path) == 0 || errno == ENOENT else { return false }
        setNextLook(nil)
        return true
    }

    /// Ends a queue of which a file cannot be read. Returns the new names of those files, or nil when it is not done.
    /// The queue goes first: without its limits it must not be read again.
    func setAside(_ now: Date) -> [URL]? {
        let stamp = SwitchAt.timestamp(now).filter(\.isNumber).prefix(14)
        var files: [URL] = []
        if case .failure = readQueue() { files.append(file) } else if !remove() { return nil }
        if case .failure = readLimits() { files.append(limitsFile) }
        setNextLook(nil)
        let moved = files.compactMap { file -> URL? in
            let aside = folder.appendingPathComponent("\(file.deletingPathExtension().lastPathComponent)-unreadable-\(stamp).json")
            return rename(file.path, aside.path) == 0 ? aside : nil
        }
        return moved.count == files.count ? moved : nil
    }

    // MARK: - Format

    /// Local times with their offset, because the user may open the file.
    private static let encode: @Sendable (Date, any Encoder) throws -> Void = { date, encoder in
        var container = encoder.singleValueContainer()
        try container.encode(SwitchAt.timestamp(date))
    }

    private static var encoder: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom(encode)
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }

    private static var decoder: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
