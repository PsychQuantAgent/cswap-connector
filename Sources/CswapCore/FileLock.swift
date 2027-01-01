import Foundation

/// Runs `body` while no other process holds the lock file. Returns nil when it is still held after `seconds`.
/// The end of the process releases the lock too.
func withFileLock<T>(_ url: URL, waiting seconds: TimeInterval, _ body: () -> T) -> T? {
    let file = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard file >= 0 else { return nil }
    // Closing alone is not enough: a process that is being started at this moment has a copy of the file until its program runs.
    defer { flock(file, LOCK_UN); close(file) }
    let deadline = ContinuousClock.now + .seconds(seconds)
    while flock(file, LOCK_EX | LOCK_NB) != 0 {
        guard ContinuousClock.now < deadline else { return nil }
        usleep(10_000)
    }
    return body()
}

/// Takes what a file holds. Of several processes that want it at the same moment, one gets it.
func claimFile(_ url: URL) -> Data? {
    let own = url.deletingLastPathComponent().appendingPathComponent("claimed-\(UUID().uuidString)")
    guard rename(url.path, own.path) == 0 else { return nil }
    defer { unlink(own.path) }
    return try? Data(contentsOf: own)
}
