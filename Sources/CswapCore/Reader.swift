import Foundation

/// Every way reading from cswap can fail. Each maps to exactly one fixed message.
public enum ReaderFailure: Error, Equatable, Sendable {
    case cswapNotFound
    case cswapError(String)
    case timedOut
    /// A read that no one waits for has more time.
    case timedOutInBackground
    case unsupportedSchema(String)
    case unsupportedPlatform

    /// Another try can work.
    var mayPass: Bool {
        switch self {
        case .timedOut, .timedOutInBackground, .cswapError: true
        default: false
        }
    }

    public var message: String {
        switch self {
        case .cswapNotFound:
            return "cswap not found; install claude-swap to see account usage"
        case .cswapError(let detail):
            return "cswap error: \(CleanText.line(detail))"
        case .timedOut:
            return "cswap did not answer within 5 s"
        case .timedOutInBackground:
            return "cswap did not answer within 30 s"
        case .unsupportedSchema(let version):
            return "unsupported cswap JSON schemaVersion \(version); update cswap-connector"
        case .unsupportedPlatform:
            return "unsupported platform"
        }
    }
}

/// The closed list of cswap calls `Reader` can make. It runs a member of this list and
/// nothing else, so no other argument list reaches cswap from here.
enum Invocation: CaseIterable {
    case list, dryRun, config

    var arguments: [String] {
        switch self {
        case .list: return Reader.listArguments
        case .dryRun: return Reader.dryRunArguments
        case .config: return Reader.configArguments
        }
    }
}

/// Runs cswap's read-only commands. Nothing here changes cswap's state.
public struct Reader: Sendable {
    /// The plugin's only cswap invocations, apart from one `cswap switch` in a file
    /// of its own. `ReaderTests` scans the sources for any other.
    public static let listArguments = ["list", "--json"]
    public static let dryRunArguments = ["auto", "--once", "--dry-run", "--json"]
    public static let configArguments = ["config", "list", "--json"]
    public static let timeout: TimeInterval = 5
    /// For looks in the background and for `switch-at` while it waits: on a busy Mac cswap can need longer.
    static let backgroundTimeout: TimeInterval = 30

    let runner: CommandRunner
    let executable: String
    let platformSupported: Bool
    /// When all reads together must have ended. nil: each has its own `timeout`.
    private var deadline: Date?
    private var timeout = Reader.timeout
    /// Gets every account list that was read, for the estimate. It has no way to change what the caller decides.
    let onRead: @Sendable ([Account]) -> Void

    public init(runner: CommandRunner = ProcessRunner(), executable: String = "cswap", platformSupported: Bool = Reader.isMacOS,
                onRead: @escaping @Sendable ([Account]) -> Void = { _ in }) {
        self.runner = runner
        self.executable = executable
        self.platformSupported = platformSupported
        self.onRead = onRead
    }

    public static var isMacOS: Bool {
        #if os(macOS)
        return true
        #else
        return false
        #endif
    }

    /// The same reader for reads that no session and no user waits for.
    var inBackground: Reader {
        var next = self
        next.timeout = Self.backgroundTimeout
        return next
    }

    /// The same reader, whose reads take no more than these seconds together.
    func within(_ seconds: TimeInterval) -> Reader {
        var next = self
        next.deadline = Date() + seconds
        return next
    }

    // MARK: - cswap list

    public func accounts() -> Result<[Account], ReaderFailure> {
        payload(.list).flatMap { data in
            guard let payload = try? JSONDecoder().decode(ListPayload.self, from: data) else {
                return .failure(.cswapError("output had no accounts"))
            }
            onRead(payload.accounts)
            return .success(payload.accounts)
        }
    }

    /// Tries once more when the first try fails and another one can work: 5 more seconds at most.
    func accountsTwice() -> Result<[Account], ReaderFailure> {
        let first = accounts()
        if case .failure(let failure) = first, failure.mayPass { return accounts() }
        return first
    }

    /// Runs a command that prints one JSON object and returns its bytes once the
    /// schema version, the error payload and the exit code have been checked.
    func payload(_ invocation: Invocation) -> Result<Data, ReaderFailure> {
        switch invoke(invocation) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let result):
            // The values of settings are passed on as they are; `SettingsBlock` keeps each on its line.
            let data = invocation == .config ? result.stdout : CleanText.json(result.stdout)
            guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else {
                return .failure(result.exitCode == 0
                    ? .cswapError("output was not JSON")
                    : .cswapError("exit code \(result.exitCode)"))
            }
            if let failure = schemaFailure(envelope.schemaVersion) { return .failure(failure) }
            if let error = envelope.error {
                return .failure(.cswapError(error.message ?? "exit code \(result.exitCode)"))
            }
            if result.exitCode != 0 { return .failure(.cswapError("exit code \(result.exitCode)")) }
            return .success(data)
        }
    }

    // MARK: - cswap auto --once --dry-run

    public func switchPreview() -> Result<SwitchPreview, ReaderFailure> {
        switch invoke(.dryRun) {
        case .failure(let failure):
            return .failure(failure)
        case .success(let result):
            let lines = String(decoding: result.stdout, as: UTF8.self)
                .split(whereSeparator: \.isNewline)
            var events: [AutoEvent] = []
            var errorMessage: String?
            for line in lines {
                let data = CleanText.json(Data(line.utf8))
                guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else { continue }
                if let failure = schemaFailure(envelope.schemaVersion) { return .failure(failure) }
                if let error = envelope.error { errorMessage = error.message }
                if let event = try? JSONDecoder().decode(AutoEvent.self, from: data) { events.append(event) }
            }
            if let errorMessage { return .failure(.cswapError(errorMessage)) }
            if result.exitCode == 3 { return .success(.blocked) }
            if let event = events.first(where: { $0.event == "switch" }), let target = event.to {
                return .success(.switchTo(target, trigger: event.trigger ?? "unknown"))
            }
            if result.exitCode == 2 || result.exitCode == 0 {
                let reason = events.first(where: { $0.event == "no-switch" })?.reason ?? "unknown"
                return .success(.noSwitch(reason: reason))
            }
            return .failure(.cswapError("exit code \(result.exitCode)"))
        }
    }

    // MARK: - Shared

    private func invoke(_ invocation: Invocation) -> Result<CommandResult, ReaderFailure> {
        guard platformSupported else { return .failure(.unsupportedPlatform) }
        let time = min(deadline?.timeIntervalSinceNow ?? timeout, timeout)
        guard time > 0 else { return .failure(.timedOut) }
        do {
            return .success(try runner.run(executable, invocation.arguments, timeout: time))
        } catch CommandFailure.notFound {
            return .failure(.cswapNotFound)
        } catch CommandFailure.timedOut {
            return .failure(timeout == Self.timeout ? .timedOut : .timedOutInBackground)
        } catch {
            return .failure(.cswapError(String(describing: error)))
        }
    }

    private func schemaFailure(_ version: SchemaVersionValue?) -> ReaderFailure? {
        switch version {
        case nil: return .unsupportedSchema("missing")
        case .integer(supportedSchemaVersion): return nil
        case .integer(let other): return .unsupportedSchema(String(other))
        case .other(let rendered): return .unsupportedSchema(rendered)
        }
    }
}
