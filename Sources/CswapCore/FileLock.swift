import Foundation

/// Runs `body` while no other process holds the lock file. Returns nil when it is still held after `seconds`.
/// Closing the file releases the lock, and so does the end of the process.
func withFileLock<T>(_ url: URL, waiting seconds: TimeInterval, _ body: () -> T) -> T? {
    let file = open(url.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
    guard file >= 0 else { return nil }
    defer { close(file) }
    let deadline = ContinuousClock.now + .seconds(seconds)
    while flock(file, LOCK_EX | LOCK_NB) != 0 {
        guard ContinuousClock.now < deadline else { return nil }
        usleep(10_000)
    }
    return body()
}
