import Foundation

/// Records readings and gives the estimate. Every failure only means that there is no estimate.
///
/// The logs are read in a process of its own (`usage-update`), so a slow read or a crash there
/// cannot hold up or stop a hook, the MCP server or a watcher.
public struct UsageTracker: Sendable {
    let store: UsageStore
    /// Starts a read of the logs and returns a function that waits for its end, for at most the given seconds.
    let startUpdate: @Sendable () -> (TimeInterval) -> Void

    public init(root: URL, startUpdate: @escaping @Sendable () -> (TimeInterval) -> Void) {
        store = UsageStore(root: root)
        self.startUpdate = startUpdate
    }

    /// With the program at `binary`, which must accept `usage-update`.
    public init(root: URL, binary: String) {
        self.init(root: root) { DetachedProcess.start(binary, ["usage-update"]) }
    }

    public func record(_ accounts: [Account]) {
        store.add(accounts, now: Date())
    }

    /// How long a session start may wait for the logs, and how old its pace may be instead.
    static let hookWait: TimeInterval = 0.5, hookAge: TimeInterval = 600
    static let toolWait: TimeInterval = 5

    /// The estimate after `reading`, which runs at the same time as the read of the logs and records the accounts.
    func estimate<T>(quick: Bool, after reading: () -> T) -> (T, UsageEstimate?) {
        let wait = startUpdate()
        let result = reading()
        let recent = store.log()?.until.map { abs(Date().timeIntervalSince($0)) < Self.hookAge } ?? false
        if !(quick && recent) { wait(quick ? Self.hookWait : Self.toolWait) }
        return (result, UsageEstimate.make(store.readings(), store.log(), now: Date()))
    }

    /// For `switch-at --status`: from what the watcher recorded. nil when another account is in use.
    public func statusLine(_ account: AccountID, _ name: String) -> String? {
        let (_, estimate) = estimate(quick: false) {}
        return estimate.flatMap { $0.account.isSame(as: account) ? "\(name): \($0.text(AccountsBlock().format))" : nil }
    }

    /// The body of `usage-update`.
    public static func update(root: URL, environment: [String: String]) {
        UsageStore(root: root).update(from: .standard(environment: environment))
    }
}

/// Starts a program that goes on when this one ends.
enum DetachedProcess {
    /// `input` is for what no other program may see, at most a few hundred bytes. Without it the process has no input.
    static func start(_ path: String, _ arguments: [String], input: String? = nil) -> (TimeInterval) -> Void {
        var actions: posix_spawn_file_actions_t?
        var attributes: posix_spawnattr_t?
        posix_spawn_file_actions_init(&actions)
        posix_spawnattr_init(&attributes)
        defer {
            posix_spawn_file_actions_destroy(&actions)
            posix_spawnattr_destroy(&attributes)
        }
        // Not the hook's output, or Claude Code would wait for it.
        for file in 0...2 as ClosedRange<Int32> { posix_spawn_file_actions_addopen(&actions, file, "/dev/null", O_RDWR, 0) }
        var ends: [Int32] = [-1, -1]
        defer { ends.filter { $0 >= 0 }.forEach { close($0) } }
        if let input {
            // It fits into the pipe, so this does not wait for the process to read it.
            guard pipe(&ends) == 0, Array(input.utf8).withUnsafeBytes({ write(ends[1], $0.baseAddress, $0.count) }) == input.utf8.count else { return { _ in } }
            posix_spawn_file_actions_adddup2(&actions, ends[0], 0)
        }
        // Its own session, so that a signal to the hook does not reach it.
        posix_spawnattr_setflags(&attributes, Int16(POSIX_SPAWN_SETSID | POSIX_SPAWN_CLOEXEC_DEFAULT))
        let argv = ([path] + arguments).map { strdup($0) } + [nil]
        defer { argv.forEach { free($0) } }
        var process: pid_t = 0
        guard posix_spawn(&process, path, &actions, &attributes, argv, environ) == 0 else { return { _ in } }

        let ended = DispatchSemaphore(value: 0)
        let child = process
        Thread.detachNewThread {
            var status: Int32 = 0
            while waitpid(child, &status, 0) < 0, errno == EINTR {}
            ended.signal()
        }
        return { seconds in _ = ended.wait(timeout: .now() + seconds) }
    }
}
