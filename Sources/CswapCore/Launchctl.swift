import Foundation

/// The calls of `launchctl`. It is found on `PATH`, like cswap, so that a test of the built program can put a fake in front of it.
struct Launchctl: Sendable {
    static let program = "launchctl"
    /// What `launchctl print` exits with when there is no such job.
    static let notFound: Int32 = 113

    let runner: CommandRunner
    let sleep: @Sendable (TimeInterval) -> Void

    func run(_ arguments: [String]) -> CommandResult? { try? runner.run(Self.program, arguments, timeout: 10) }

    /// nil when launchd does not say.
    func has(_ target: String) -> Bool? {
        switch run(["print", target])?.exitCode {
        case 0?: true
        case Self.notFound?: false
        default: nil
        }
    }

    /// Whether launchd confirmed that the job is gone. `bootout` can return before it is, and a `bootstrap` in that time fails.
    func end(_ target: String) -> Bool {
        _ = run(["bootout", target])
        for _ in 0..<20 {
            if has(target) == false { return true }
            sleep(0.5)
        }
        return false
    }
}
