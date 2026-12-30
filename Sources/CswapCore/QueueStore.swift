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
    var history: URL { folder.appendingPathComponent("history.jsonl") }
    var nextLook: URL { folder.appendingPathComponent("next-look") }
    private var lock: URL { folder.appendingPathComponent("lock") }

    // MARK: - Reading

    /// Needs no lock, because the file is only ever replaced as a whole.
    public func read() -> Content {
        guard let data = try? Data(contentsOf: file) else {
            return FileManager.default.fileExists(atPath: file.path) ? .unreadable("\(file.path) cannot be opened") : .none
        }
        struct Header: Decodable { let format: Int }
        guard let header = try? Self.decoder.decode(Header.self, from: data) else { return .unreadable("\(file.path) is damaged") }
        guard header.format <= Queue.currentFormat else { return .unreadable("\(file.path) was written by a newer version of the plugin") }
        guard let queue = try? Self.decoder.decode(Queue.self, from: data), !queue.accounts.isEmpty else { return .unreadable("\(file.path) is damaged") }
        return .queue(queue)
    }

    var queue: Queue? {
        if case .queue(let queue) = read() { return queue }
        return nil
    }

    /// The switches that still count against frequent switching, whichever queue or `switch-at` made them.
    func recentSwitches(_ now: Date) -> [Date] {
        lastSwitches(Queue.pauseAfter.switches).map { $0.confirmed ?? $0.at }.filter { $0 > now - Queue.pauseAfter.time }
    }

    /// The time before which nothing may switch, or nil. A switch of the queue that may still be running counts too.
    func earliestSwitch(_ now: Date) -> Date? {
        (recentSwitches(now) + [queue?.openAttempt(now)?.at].compactMap { $0 }).max().map { $0 + Queue.betweenSwitches }.flatMap { $0 > now ? $0 : nil }
    }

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
        next.revision += 1
        do {
            let new = folder.appendingPathComponent("queue-\(UUID().uuidString).new")
            defer { try? FileManager.default.removeItem(at: new) }
            try writePrivate(Self.encoder.encode(next), to: new)
            guard rename(new.path, file.path) == 0 else { return String(cString: strerror(errno)) }
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    /// Created with its mode, so that it is never readable for others, not even for a moment.
    private func writePrivate(_ data: Data, to url: URL) throws {
        let descriptor = open(url.path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { throw CocoaError(.fileWriteUnknown) }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: data)
        try handle.synchronize()
    }

    /// Writes each switch once, also when a crash made the queue find it again.
    func add(_ record: SwitchRecord) {
        guard !lastSwitches(Queue.pauseAfter.switches).contains(where: record.isSame) else { return }
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .custom(Self.encode)
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        let descriptor = open(history.path, O_CREAT | O_WRONLY | O_APPEND | O_CLOEXEC, 0o600)
        guard descriptor >= 0, let data = try? encoder.encode(record) else { return }
        try? FileHandle(fileDescriptor: descriptor, closeOnDealloc: true).write(contentsOf: data + Data("\n".utf8))
    }

    /// Without a time there is nothing to look for.
    func setNextLook(_ time: Date?) {
        guard let time else { unlink(nextLook.path); return }
        let descriptor = open(nextLook.path, O_CREAT | O_WRONLY | O_CLOEXEC, 0o600)
        guard descriptor >= 0 else { return }
        close(descriptor)
        try? FileManager.default.setAttributes([.modificationDate: time], ofItemAtPath: nextLook.path)
    }

    /// The program checks again what the wrapper has checked: another session may have looked in the meantime.
    func isDue(_ now: Date) -> Bool {
        let date = (try? FileManager.default.attributesOfItem(atPath: nextLook.path))?[.modificationDate] as? Date
        return date.map { $0 <= now } ?? false
    }

    /// Of several processes, one gets true.
    func claimNextLook() -> Bool { unlink(nextLook.path) == 0 }

    /// Returns whether the queue is gone.
    func remove() -> Bool {
        guard unlink(file.path) == 0 || errno == ENOENT else { return false }
        setNextLook(nil)
        return true
    }

    /// Returns the new name of a file that cannot be read.
    func setAside(_ now: Date) -> URL? {
        let stamp = SwitchAt.timestamp(now).filter(\.isNumber).prefix(14)
        let aside = folder.appendingPathComponent("queue-unreadable-\(stamp).json")
        setNextLook(nil)
        return rename(file.path, aside.path) == 0 ? aside : nil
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
