import Foundation

/// The home directory that `cswap` and Claude Code use: `HOME`. Foundation ignores it on macOS,
/// so a test with a temporary home would write to the real one.
public func homeDirectory(_ environment: [String: String] = ProcessInfo.processInfo.environment) -> URL {
    if let home = environment["HOME"], home.hasPrefix("/") { return URL(fileURLWithPath: home, isDirectory: true) }
    return FileManager.default.homeDirectoryForCurrentUser
}
