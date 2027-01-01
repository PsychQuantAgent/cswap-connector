import Foundation

/// The programs that the wrapper installed, one folder per version of the plugin, and the clean-up of old ones.
///
/// Open sessions keep the version they started with, and a registered switch or queue keeps the one that
/// registered it. So a version goes only when it was not used for `unusedFor`, is not registered and does
/// not run. In doubt it stays: a version too many costs about 23 MB, one too few a registered switch.
public struct ProgramVersions {
    /// Longer than most holidays with a session left open. Such a session is mostly safe anyway,
    /// because its MCP server runs; and if its program is gone, the wrapper downloads it again.
    static let unusedFor: TimeInterval = 14 * 86400
    static let program = "cswap-connector"
    /// The wrapper sets its date each time it starts the program.
    static let lastUsed = "last-used"

    let dataRoot: URL
    let launchAgents: URL
    /// The LaunchAgents of this plugin, which must be readable before anything is removed.
    let own: Set<String>
    let now: () -> Date
    /// The paths of all running programs, or nil when they are not known.
    let running: () -> Set<String>?

    public init(agent: QueueAgent, old: OldRegistration) {
        self.init(agent: agent, old: old, running: RunningPrograms.paths)
    }

    init(agent: QueueAgent, old: OldRegistration, now: @escaping () -> Date = { Date() }, running: @escaping () -> Set<String>?) {
        dataRoot = agent.dataRoot
        launchAgents = agent.launchAgents
        own = [agent.plistURL.lastPathComponent, old.plistURL.lastPathComponent]
        lockURL = agent.dataRoot.appendingPathComponent("\(old.label).lock")
        self.now = now
        self.running = running
    }

    /// 0.7.0 holds it while it registers something, and every version while it removes others.
    private let lockURL: URL
    private var root: URL { dataRoot.appendingPathComponent("versions") }

    /// Returns the versions it removed. Reads one folder, and more only when a version was not used for long.
    @discardableResult
    public func removeUnused() -> [String] {
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: root.path)) ?? []).filter(Self.isVersion).sorted()
        guard names.contains(where: { isOld($0) }) else { return [] }
        return withFileLock(lockURL, waiting: 1) {
            guard !otherLabelIsLocked(), let running = running(), !running.isEmpty, let registered = registered() else { return [] }
            let used = Set(running.union(registered).map(Self.realPath))
            return names.filter { name in
                let program = root.appendingPathComponent(name).appendingPathComponent(Self.program)
                return isOld(name) && !used.contains(Self.realPath(program.path)) && remove(name)
            }
        } ?? []
    }

    /// A trial registers under a label of its own, which has its own lock.
    private func otherLabelIsLocked() -> Bool {
        let files = (try? FileManager.default.contentsOfDirectory(atPath: dataRoot.path)) ?? []
        return files.contains { file in
            file.hasSuffix(".lock") && !file.hasPrefix("usage-") && file != lockURL.lastPathComponent
                && withFileLock(dataRoot.appendingPathComponent(file), waiting: 0) { true } == nil
        }
    }

    static func isVersion(_ name: String) -> Bool {
        name.wholeMatch(of: /[0-9]+\.[0-9]+\.[0-9]+/) != nil
    }

    /// Whether it is a folder that was neither installed nor used for long.
    private func isOld(_ name: String) -> Bool {
        let folder = root.appendingPathComponent(name)
        guard let installed = Self.changed(folder.path, S_IFDIR) else { return false }
        let used = Self.changed(folder.appendingPathComponent(Self.lastUsed).path, S_IFREG) ?? installed
        return now().timeIntervalSince(max(installed, used)) > Self.unusedFor
    }

    /// Removes the files that the wrapper makes, and then the empty folder. With anything else in it, it removes nothing.
    private func remove(_ name: String) -> Bool {
        let folder = root.appendingPathComponent(name)
        let lock = "install.lock"
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return false }
        for file in files {
            let path = folder.appendingPathComponent(file).path
            if file == lock {
                guard Self.changed(path, S_IFDIR) != nil,
                      (try? FileManager.default.contentsOfDirectory(atPath: path))?.allSatisfy({ $0 == "pid" }) == true else { return false }
            } else {
                guard [Self.program, Self.lastUsed, "last-download-failure"].contains(file)
                        || file.wholeMatch(of: /download\.[A-Za-z0-9]{6}/) != nil,
                      Self.changed(path, S_IFREG) != nil else { return false }
            }
        }
        // Again, because a session may have started it in the meantime.
        guard isOld(name) else { return false }
        // The program first: without it the version counts as not installed, whatever happens then.
        for file in files.sorted(by: { a, b in a == Self.program && b != Self.program }) {
            let path = folder.appendingPathComponent(file).path
            if file == lock {
                unlink(path + "/pid")
                rmdir(path)
            } else {
                unlink(path)
            }
        }
        return rmdir(folder.path) == 0
    }

    /// The programs that LaunchAgents start, of any label, or nil when that is not known.
    private func registered() -> [String]? {
        let folder = launchAgents
        guard FileManager.default.fileExists(atPath: folder.path) else { return [] }
        guard let files = try? FileManager.default.contentsOfDirectory(atPath: folder.path) else { return nil }
        var programs: [String] = []
        for file in files where file.hasSuffix(".plist") {
            let plist = (try? Data(contentsOf: folder.appendingPathComponent(file)))
                .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
            // launchd starts `Program` when both are there.
            let named = [plist?["Program"] as? String, (plist?["ProgramArguments"] as? [String])?.first].compactMap { $0 }
            programs += named
            if named.isEmpty, own.contains(file) || file.contains(Self.program) {
                return nil
            }
        }
        return programs
    }

    // MARK: - Files

    /// The date of a file of the given kind. A symbolic link is neither a folder nor a file.
    private static func changed(_ path: String, _ kind: mode_t) -> Date? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == kind else { return nil }
        return Date(timeIntervalSince1970: TimeInterval(info.st_mtimespec.tv_sec))
    }

    /// Without symbolic links, as the system reports running programs.
    private static func realPath(_ path: String) -> String {
        guard let resolved = realpath(path, nil) else { return path }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}

enum RunningPrograms {
    /// The paths of the programs that run now, or nil when the system does not even name this one.
    static func paths() -> Set<String>? {
        // More than needed now, because programs start in the meantime.
        var ids = [pid_t](repeating: 0, count: Int(max(proc_listallpids(nil, 0), 0)) + 256)
        let count = proc_listallpids(&ids, Int32(ids.count * MemoryLayout<pid_t>.stride))
        guard count > 0, Int(count) < ids.count else { return nil }
        var buffer = [CChar](repeating: 0, count: 4 * Int(MAXPATHLEN))
        var paths: Set<String> = []
        var foundSelf = false
        for id in ids.prefix(Int(count)) {
            // Fails for a program that has just ended.
            let length = proc_pidpath(id, &buffer, UInt32(buffer.count))
            guard length > 0 else { continue }
            paths.insert(String(decoding: buffer[..<Int(length)].map(UInt8.init(bitPattern:)), as: UTF8.self))
            if id == getpid() { foundSelf = true }
        }
        return foundSelf ? paths : nil
    }
}
