import Foundation

/// How runs of `switch-at` ended, kept until the next session start has told Claude.
public struct EndReports: Sendable {
    /// Starts every report. Not `cswap-connector:`, which starts the line that says cswap could not be read.
    static let heading = "cswap switch report:"
    /// Appended by the hook, because its reader is Claude.
    static let instruction = "This is shown once. Tell the user about it in your next reply, and set up nothing new unless the user asks."

    let root: URL
    let label: String

    public init(root: URL, label: String) {
        self.root = root
        self.label = label
    }

    private var prefix: String { "\(label).ended" }
    /// The report of the run registered last.
    var url: URL { root.appendingPathComponent("\(prefix).txt") }
    var hasCurrent: Bool { FileManager.default.fileExists(atPath: url.path) }

    /// The report of a run that ends now. One that nobody has seen stays beside it, and after a crash the same one is not repeated.
    func add(_ text: String) {
        guard (try? String(contentsOf: url, encoding: .utf8)) != text else { return }
        setAside()
        write(text)
    }

    /// The run goes on, because its end could not be stored.
    func takeBack() { unlink(url.path) }
    /// Only the report about this run, and not one of a later run. The time tells them apart: the accounts of a queue
    /// can have another order by now.
    func takeBack(endedAt time: Date) {
        guard let text = try? String(contentsOf: url, encoding: .utf8), let start = text.range(of: Self.endedAt)?.upperBound,
              let end = text[start...].range(of: ": ")?.lowerBound, let ended = AccountsBlock.parseDate(String(text[start..<end])) else { return }
        // The Mac can be in another time zone by now.
        if abs(ended.timeIntervalSince(time)) < 1 { takeBack() }
    }
    static func ended(_ time: Date) -> String { "\(endedAt)\(SwitchAt.timestamp(time)): " }
    private static let endedAt = " ended at "

    /// Keeps the first report of a run: one that is started again after its end knows less.
    func write(_ text: String) {
        guard !hasCurrent else { return }
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try? Data(text.utf8).write(to: url, options: .atomic)
    }

    /// Makes room for a new run without losing a report nobody has seen.
    /// Returns where the report went, if there was one.
    @discardableResult
    func setAside() -> URL? {
        let aside = root.appendingPathComponent("\(prefix)-\(UUID().uuidString).txt")
        return rename(url.path, aside.path) == 0 ? aside : nil
    }

    /// Returns the waiting reports, oldest first, and removes them. Of several sessions that start at once, one gets each report.
    public func take() -> [String] {
        let keys: [URLResourceKey] = [.contentModificationDateKey]
        let files = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: keys)) ?? []
        let written = { (file: URL) in (try? file.resourceValues(forKeys: Set(keys)).contentModificationDate) ?? .distantPast }
        return files.filter { $0.lastPathComponent.hasPrefix(prefix) && $0.pathExtension == "txt" }
            .map { (file: $0, date: written($0)) }
            .sorted { $0.date < $1.date }
            .compactMap { file, _ in
                let claimed = root.appendingPathComponent("claimed-\(UUID().uuidString)")
                guard rename(file.path, claimed.path) == 0 else { return nil }
                defer { try? FileManager.default.removeItem(at: claimed) }
                return try? String(contentsOf: claimed, encoding: .utf8)
            }
    }
}
