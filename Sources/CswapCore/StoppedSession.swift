import Foundation

/// A main session that the weekly or 5-hour limit has stopped, for its waiting process.
struct StoppedSession: Codable, Equatable {
    /// Of the waiting process. Another id means that the session was stopped again, and another process waits.
    let id: String
    let at: Date
    /// The one limit that stopped it.
    let limits: LimitErrors
    /// When the message to go on was sent.
    var sent: Date?
    /// The message has arrived. The file stays, because Claude Code still starts the task at the reset.
    var arrived: Bool?

    /// Whether `notice` tells of leaving the account whose limit stopped this session: it names the same window and reset.
    /// After a switch, sessions go on with the old login for a while, so the stop can be a little later than the switch.
    func stopped(byLeft notice: SwitchNotice) -> Bool {
        at <= notice.at + SwitchNotice.oldLogin
            && (Self.same(limits.weekly, notice.limits.weekly) || Self.same(limits.session, notice.limits.session))
    }

    private static func same(_ mine: [Date], _ theirs: [Date]) -> Bool {
        mine.contains { reset in theirs.contains { abs($0.timeIntervalSince(reset)) <= LimitErrors.tolerance } }
    }

    /// One file per Claude Code process, not per session: `/clear` gives the same process another session.
    struct Store: Sendable {
        let root: URL
        let process: pid_t

        static let folder = "stopped"

        private var url: URL { root.appendingPathComponent(Self.folder).appendingPathComponent("\(process).json") }

        func load() -> StoppedSession? {
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            return (try? Data(contentsOf: url)).flatMap { try? decoder.decode(StoppedSession.self, from: $0) }
        }

        @discardableResult
        func save(_ session: StoppedSession) -> Bool {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            do {
                try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try encoder.encode(session).write(to: url, options: .atomic)
                return true
            } catch {
                return false
            }
        }

        func remove() { try? FileManager.default.removeItem(at: url) }

        /// Reads and changes the file while no other process does: the waiting one must not bring back what a prompt has
        /// removed. Without the lock after a second a hook goes on all the same, because its own time is short. Not inside of another one.
        func changing<T>(_ body: () -> T) -> T { whenFree(body) ?? body() }

        /// The same, or nil when another process does not let go.
        func whenFree<T>(_ body: () -> T) -> T? {
            try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            return withFileLock(url.deletingPathExtension().appendingPathExtension("lock"), waiting: 1, body)
        }
    }
}

/// The waiting process of one stopped session. It sleeps, and looks at two small files and the clock now and then.
///
/// It ends when the session goes on in another way, is stopped again or has ended, and before the limit resets,
/// because Claude Code goes on by itself then.
struct WakeUp {
    /// Precise enough next to a delay of minutes.
    static let interval: TimeInterval = 30

    /// Two minutes, until no session uses the old login any more. Then five more minutes over which the sessions are
    /// spread: each one sends its whole conversation again, and together they would load the new account at one moment.
    static func randomDelay() -> TimeInterval { SwitchNotice.oldLogin + .random(in: 0...300) }

    let stopped: StoppedSession.Store
    let notices: NoticeStore
    let id: String
    let delay: TimeInterval
    let isRunning: () -> Bool
    let now: () -> Date
    let sleep: (TimeInterval) -> Void
    let send: (String) -> Void

    func run() {
        var wake: (notice: SwitchNotice, at: Date)?
        while let session = stopped.load(), session.id == id, isRunning(), let reset = (session.limits.weekly + session.limits.session).max(),
              now() < reset - LimitErrors.tolerance {
            let current = notices.current()
            // The account whose limit stopped the session is in use again, so going on would fail.
            if let left = wake?.notice, current?.led(to: left.fromAccount ?? AccountID(email: left.from)) == true { wake = nil }
            if wake == nil, let current, session.stopped(byLeft: current) { wake = (current, now() + delay) }
            let left = wake.map { $0.at.timeIntervalSince(now()) } ?? .infinity
            if let wake, left <= 0 {
                let isDone: Void? = stopped.whenFree {
                    // A prompt can have come since the file was read.
                    guard var told = stopped.load(), told.id == id else { return }
                    told.sent = now()
                    // Before the message, because its arrival changes the file.
                    stopped.save(told)
                    send(wake.notice.followed(by: current ?? wake.notice).textToContinue)
                }
                if isDone != nil { return }
            }
            sleep(min(Self.interval, max(1, left)))
        }
        stopped.changing { if stopped.load()?.id == id { stopped.remove() } }
    }

    /// The body of `wait-for-switch`.
    static func run(root: URL, id: String, environment: [String: String]) {
        guard let stopped = StoppedSession.Store(root: root, environment: environment), let inbox = SessionInbox(environment: environment) else { return }
        WakeUp(
            stopped: stopped, notices: NoticeStore(root: root), id: id, delay: randomDelay(),
            isRunning: { kill(stopped.process, 0) == 0 }, now: { Date() }, sleep: { seconds in Thread.sleep(forTimeInterval: seconds) },
            send: inbox.send
        ).run()
    }
}

extension StoppedSession.Store {
    /// nil in a session that cannot get a message: Claude Code before 2.1.224, or without an inbox.
    init?(root: URL, environment: [String: String]) {
        guard SessionInbox(environment: environment) != nil, let process = environment["CLAUDE_PID"].flatMap({ pid_t($0) }), process > 1 else { return nil }
        self.init(root: root, process: process)
    }
}

/// The inbox of the session that started this process, and of no other.
///
/// Claude Code documents the socket and the token for hooks that post to their own session, but not the form of the message.
/// It is the one that Claude Code 2.1.358 shows in its debug log. If a later version drops it, nothing arrives, and the prompt hook says so.
struct SessionInbox {
    static let tokenVariable = "CLAUDE_CODE_MESSAGING_TOKEN"
    private let path: String
    private let token: String

    init?(environment: [String: String]) {
        guard let path = environment["CLAUDE_CODE_MESSAGING_SOCKET"], !path.isEmpty,
              let token = environment[Self.tokenVariable], !token.isEmpty else { return nil }
        (self.path, self.token) = (path, token)
    }

    /// The process must end right after this: on macOS, Claude Code accepts the token only from a process that is gone.
    func send(_ text: String) {
        let connection = socket(AF_UNIX, SOCK_STREAM, 0)
        guard connection >= 0 else { return }
        defer { close(connection) }
        var on: Int32 = 1, limit = timeval(tv_sec: 10, tv_usec: 0)
        setsockopt(connection, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        setsockopt(connection, SOL_SOCKET, SO_SNDTIMEO, &limit, socklen_t(MemoryLayout<timeval>.size))
        guard Self.withAddress(path, { connect(connection, $0, $1) }) == 0 else { return }
        let lines = [["type": "auth", "token": token], ["type": "user", "message": ["role": "user", "content": text]]].map { jsonString($0) + "\n" }
        let bytes = Array(lines.joined().utf8)
        var done = 0
        while done < bytes.count {
            let count = bytes.withUnsafeBytes { write(connection, $0.baseAddress! + done, bytes.count - done) }
            guard count > 0 else { return }
            done += count
        }
    }

    /// Returns -1 for a path that does not fit.
    static func withAddress(_ path: String, _ body: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: address.sun_path) else { return -1 }
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: bytes) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { body($0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
    }
}
