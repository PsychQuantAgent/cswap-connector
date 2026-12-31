import Foundation

/// The only component that changes cswap's state: each call switches to one account.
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

    /// `number` must come from a list that was just read, because it can change. The caller must still read the list
    /// again to know which account is active.
    private func switchTo(_ number: Int) -> Reply {
        do {
            // --json never prompts.
            let result = try runner.run(executable, ["switch", String(number), "--json"], timeout: Self.timeout)
            if let message = (try? JSONDecoder().decode(Envelope.self, from: result.stdout))?.error?.message {
                return Reply(error: CleanText.line(message))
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
        /// The account list after it. nil when it could not be read.
        let accounts: [Account]?
        /// Its line in the history, which says what is known about it. nil when it has certainly failed.
        let line: SwitchRecord?
        /// Why the history does not say what is known.
        let trouble: String?
    }

    /// Switches, reads the list again, and brings the line of the start in the history up to date. Only with the lock.
    /// It worked when `to` is active then, whatever cswap reported.
    /// `before` is the list just read. When it does not have this account exactly once, nothing is switched.
    func attempt(_ to: AccountID, in before: [Account], reader: Reader, line start: SwitchRecord, store: QueueStore, now: () -> Date) -> Attempt {
        var line: SwitchRecord? = start, trouble: String?
        func keep(_ new: SwitchRecord?) {
            trouble = new == line ? nil : store.put(new, inPlaceOf: line)
            if trouble == nil { line = new }
        }
        func done(_ error: String?, _ accounts: [Account]?) -> Attempt { Attempt(error: error, accounts: accounts, line: line, trouble: trouble) }

        let found = before.matching(to)
        guard let target = found.first, found.count == 1 else {
            keep(nil)
            let name = AccountNames(before).name(to)
            return done(found.isEmpty ? "\(name) is not in cswap any more" : "cswap lists \(name) more than once", before)
        }
        let reply = switchTo(target.number)
        // Before the list is read, so that this is not lost when the program is stopped in between.
        if reply.exited, reply.error == nil { keep(start.worked(now())) }
        let detail = reply.error.map { " (cswap: \($0))" } ?? ""
        switch reader.accounts() {
        case .failure(let failure):
            return done("no reading, \(failure.message)\(detail)", nil)
        case .success(let accounts):
            if accounts.uses(to) {
                keep(line?.worked(now()))
                return done(nil, accounts)
            }
            if reply.exited, reply.error != nil || accounts.active != nil { keep(nil) }
            let active = accounts.active.map { AccountNames(accounts).name($0.id) } ?? "no account"
            return done("\(active) is \(accounts.active?.id == before.active?.id ? "still " : "")active\(detail)", accounts)
        }
    }
}
