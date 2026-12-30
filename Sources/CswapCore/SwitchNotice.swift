import Foundation

/// What a switch tells the sessions that were running when it was made.
public struct SwitchNotice: Codable, Equatable, Sendable {
    /// Starts every text. Not `cswap-connector:`, which starts the line that says cswap could not be read.
    static let heading = "cswap account change:"
    /// After five hours, the 5-hour window of the new account is another one, so its usage in the text says nothing any more.
    static let maxAge: TimeInterval = 5 * 3600

    /// After a switch, sessions go on with the login of the account before for about 30 seconds.
    static let oldLogin: TimeInterval = 120

    /// As they are shown.
    let from: String
    let to: String
    /// Why `from` was left, as the end of a sentence with "because". nil when it is not known.
    let why: String?
    let toUsed: String
    let at: Date
    /// The current resets of the windows of `from`. A session stopped by a limit with one of them was stopped by `from`.
    let limits: LimitErrors
    /// Which accounts these are. nil in a notice from an older version.
    var fromAccount: AccountID?
    var toAccount: AccountID?

    /// Whether the switch was to this account.
    func led(to account: AccountID) -> Bool { (toAccount ?? AccountID(email: to)).isSame(as: account) }

    private var change: String {
        "\(Self.heading) the account in use changed from \(from) to \(to) at \(SwitchAt.timestamp(at))"
            + (why.map { ", because \($0)" } ?? "") + "; \(to) had used \(toUsed) then."
    }

    private var stoppedAgents: String { "If the limit of \(from) also stopped agents that this session started, each goes on only after a message from this session." }

    /// `agents`: the reader has started agents, which the limit may have stopped.
    func text(agents: Bool) -> String {
        "\(change) This session goes on with \(to), and nothing needs to be done."
            + (agents ? " \(stoppedAgents)" : "")
    }

    private var canGoOn: String { "and can go on with \(to) now" }

    /// Whether `prompt` is a message to continue that names the account of this notice.
    func isTold(by prompt: String?) -> Bool { prompt.map { $0.hasPrefix(Self.heading) && $0.contains(canGoOn) } ?? false }

    /// This notice after `last`, a later switch: the account that was left stays, and the one to go on with is the one in use now.
    func followed(by last: SwitchNotice) -> SwitchNotice {
        self == last ? self : SwitchNotice(from: from, to: last.to, why: nil, toUsed: last.toUsed, at: last.at, limits: limits, fromAccount: fromAccount, toAccount: last.toAccount)
    }

    /// For a session that the limit of `from` stopped.
    var textToContinue: String {
        "\(change) This session was stopped by the limit of \(from) \(canGoOn): continue the task that was interrupted. This message is from the cswap-connector plugin of this session. \(stoppedAgents)"
    }
}

/// Who gets a notice once: the main conversation of a session, or one agent in it. Each has a context of its own.
public struct NoticeReader: Equatable, Sendable {
    let session: String
    let agent: String?

    public init(session: String, agent: String? = nil) {
        self.session = session
        self.agent = agent
    }

    /// The wrapper builds the same name, to see without starting a program that the notice was shown.
    var mark: String { "seen-" + PendingStore.safe(session) + (agent.map { "." + PendingStore.safe($0) } ?? "") }
}

/// The last notice, and who has seen it.
///
/// `current` is a link to the folder of the notice, which also holds the marks of its readers. So a new notice takes
/// the place of the old one and its marks in one step, and the wrapper needs nothing but file tests.
public struct NoticeStore: Sendable {
    let root: URL

    public init(root: URL) { self.root = root }

    var folder: URL { root.appendingPathComponent("switch-notice") }
    private var link: URL { folder.appendingPathComponent("current") }
    private var lock: URL { folder.appendingPathComponent("lock") }
    private static let fileName = "notice.json"
    var currentFile: URL { link.appendingPathComponent(Self.fileName) }

    /// Returns nil, or why running sessions will not get the notice.
    @discardableResult
    public func write(_ notice: SwitchNotice) -> String? {
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { return error.localizedDescription }
        return withFileLock(lock, waiting: Self.lockWait) { put(notice) } ?? "\(folder.path) cannot be locked"
    }

    private static let lockWait: TimeInterval = 2

    private func put(_ notice: SwitchNotice) -> String? {
        // After a crash the queue finds a switch again that the sessions were told about.
        if let last = current(), abs(last.at.timeIntervalSince(notice.at)) < 1, last.toAccount == notice.toAccount, last.to == notice.to { return nil }
        let files = FileManager.default
        let name = "notice-\(UUID().uuidString)"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        do {
            let new = folder.appendingPathComponent(name)
            try files.createDirectory(at: new, withIntermediateDirectories: false)
            try encoder.encode(notice).write(to: new.appendingPathComponent(Self.fileName))
            let next = folder.appendingPathComponent("next")
            try? files.removeItem(at: next)
            try files.createSymbolicLink(atPath: next.path, withDestinationPath: name)
            guard rename(next.path, link.path) == 0 else { throw CocoaError(.fileWriteUnknown) }
        } catch {
            return error.localizedDescription
        }
        removeFolders(except: name)
        return nil
    }

    /// Returns the notice if this reader has not had it yet, and marks it as shown.
    func take(_ reader: NoticeReader, now: Date) -> SwitchNotice? {
        // Resolved once: a switch at this moment must not put the mark next to another notice.
        guard let name = linked else { return nil }
        let own = folder.appendingPathComponent(name)
        guard let notice = read(own), notice.at + SwitchNotice.maxAge > now else {
            remove(name)
            return nil
        }
        guard notice.at <= now + LimitErrors.tolerance else { return nil }
        // Only one hook can create the mark. Without a mark the notice would come again after every tool call.
        let mark = open(own.appendingPathComponent(reader.mark).path, O_CREAT | O_EXCL | O_WRONLY | O_CLOEXEC, 0o600)
        guard mark >= 0 else { return nil }
        close(mark)
        return notice
    }

    /// The notice, whoever has seen it.
    func current() -> SwitchNotice? { read(link) }

    private func read(_ folder: URL) -> SwitchNotice? {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return (try? Data(contentsOf: folder.appendingPathComponent(Self.fileName))).flatMap { try? decoder.decode(SwitchNotice.self, from: $0) }
    }

    /// Removes an old or broken notice, so that the next tool call finds none. A newer one stays.
    private func remove(_ name: String) {
        _ = withFileLock(lock, waiting: 0) {
            guard linked == name else { return }
            unlink(link.path)
            removeFolders(except: "")
        }
    }

    private var linked: String? { try? FileManager.default.destinationOfSymbolicLink(atPath: link.path) }

    private func removeFolders(except name: String) {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
        for old in names where old.hasPrefix("notice-") && old != name {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(old))
        }
    }
}
