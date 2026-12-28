import Foundation

/// The only component that changes cswap's state: each call switches to one named account.
/// Only `SwitchAt` uses it (see `ReaderTests`).
public struct AccountSwitcher: Sendable {
    /// cswap can wait for several locks, the Keychain and a token refresh in one
    /// switch. Ending it halfway is worse than waiting.
    static let timeout: TimeInterval = 120

    let runner: CommandRunner
    let executable: String

    public init(runner: CommandRunner = ProcessRunner(), executable: String = "cswap") {
        self.runner = runner
        self.executable = executable
    }

    struct Reply: Equatable {
        /// cswap's error, or nil when it reported none.
        var error: String?
        /// False when cswap was stopped at the timeout: what it started may still take effect.
        var exited = true
    }

    /// The caller must still read the account list to know which account is active.
    func switchTo(_ email: String) -> Reply {
        do {
            // --json never prompts.
            let result = try runner.run(executable, ["switch", email, "--json"], timeout: Self.timeout)
            if let message = (try? JSONDecoder().decode(Envelope.self, from: result.stdout))?.error?.message {
                return Reply(error: message.split(whereSeparator: \.isNewline).joined(separator: " "))
            }
            return Reply(error: result.exitCode == 0 ? nil : "exit code \(result.exitCode)")
        } catch CommandFailure.notFound {
            return Reply(error: "not found")
        } catch CommandFailure.timedOut {
            return Reply(error: "no answer within \(Int(Self.timeout)) s", exited: false)
        } catch {
            return Reply(error: String(describing: error))
        }
    }
}
