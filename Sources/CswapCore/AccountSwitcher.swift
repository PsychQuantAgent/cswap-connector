import Foundation

/// The only component that changes cswap's state: each call switches to one named account.
/// Only `SwitchAt` and `QueueSwitch` use it (see `ReaderTests`).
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

extension AccountSwitcher {
    struct Attempt: Equatable {
        /// nil when the account is in use now.
        let error: String?
        /// The account list after it. nil when it could not be read, so it is not known whether the switch worked.
        let accounts: [Account]?
        /// False when what cswap started may still take effect.
        let exited: Bool

        var isSettled: Bool { accounts != nil && exited }
    }

    /// Switches and reads the list again. It worked when `to` is active then, whatever cswap reported.
    func attempt(_ to: String, reader: Reader) -> Attempt {
        let reply = switchTo(to)
        let detail = reply.error.map { " (cswap: \($0))" } ?? ""
        switch reader.accounts() {
        case .failure(let failure):
            return Attempt(error: "no reading, \(failure.message)\(detail)", accounts: nil, exited: reply.exited)
        case .success(let accounts):
            let active = accounts.first { $0.active == true }?.email
            return Attempt(error: active == to ? nil : "\(active ?? "no account") is still active\(detail)", accounts: accounts, exited: reply.exited)
        }
    }
}
