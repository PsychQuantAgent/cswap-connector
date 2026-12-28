import Foundation

public struct SwitchAgentError: Error, Equatable, Sendable {
    public let message: String
}

/// Keeps one `switch-at`, a single switch or a plan, running outside any terminal or Claude session, as a per-user LaunchAgent.
///
/// The LaunchAgent file is the registration: launchd starts it again at the next
/// login while the file exists, and the run removes the file when it ends.
/// How it ended waits in `reports` for the next session start.
public struct SwitchAgent {
    public static let defaultLabel = "com.psychquantagent.cswap-connector.switch-at"
    /// Overrides the label, so a trial never touches the user's own registration.
    public static let labelVariable = "CSWAP_CONNECTOR_AGENT_LABEL"
    /// The variables that decide which accounts cswap sees.
    static let passedVariables = ["CLAUDE_CONFIG_DIR", "CLAUDE_SECURESTORAGE_CONFIG_DIR", "XDG_DATA_HOME"]
    static let launchctl = "/bin/launchctl"
    static let polls = 20

    let label: String
    let launchAgents: URL
    let dataRoot: URL
    let runner: CommandRunner
    let uid: uid_t
    let now: () -> Date
    let sleep: (TimeInterval) -> Void

    public init(
        label: String = SwitchAgent.defaultLabel,
        launchAgents: URL = homeDirectory().appendingPathComponent("Library/LaunchAgents"),
        dataRoot: URL,
        runner: CommandRunner = ProcessRunner(),
        uid: uid_t = getuid(),
        now: @escaping () -> Date = { Date() },
        sleep: @escaping (TimeInterval) -> Void = { Thread.sleep(forTimeInterval: $0) }
    ) {
        self.label = label
        self.launchAgents = launchAgents
        self.dataRoot = dataRoot
        self.runner = runner
        self.uid = uid
        self.now = now
        self.sleep = sleep
    }

    var plistURL: URL { launchAgents.appendingPathComponent("\(label).plist") }
    var logURL: URL { dataRoot.appendingPathComponent("switch-at.log") }
    var progress: PlanProgressStore { PlanProgressStore(root: dataRoot, label: label) }
    var reports: EndReports { EndReports(root: dataRoot, label: label) }
    var question: PlanQuestion { PlanQuestion(root: dataRoot, label: label) }
    private var target: String { "gui/\(uid)/\(label)" }

    // MARK: - Commands

    /// Writes the LaunchAgent, starts it, and returns once launchd reports it running.
    /// `binary` must be a path that a plugin update keeps with the same version in it: that of the running program, not one in the plugin cache.
    public func register(
        _ options: SwitchAtOptions, binary: String, cswap: String, environment: [String: String]
    ) -> Result<String, SwitchAgentError> {
        register(.single(options), binary: binary, cswap: cswap, environment: environment)
    }

    public func register(
        _ plan: SwitchPlan, replace: Bool = false, binary: String, cswap: String, environment: [String: String]
    ) -> Result<String, SwitchAgentError> {
        guard replace else { return register(.plan(plan), binary: binary, cswap: cswap, environment: environment) }
        return withLock(for: Self.commandWait) { replaceLocked(with: plan, binary: binary, cswap: cswap, environment: environment) }
    }

    public static let nothingToReplace = SwitchAtOutcome(
        exit: .agentFailed, line: "no plan is running that could be replaced; register the new one without --replace")

    /// When the LaunchAgent file was written. It stays the same when launchd starts the run again.
    public var registeredAt: Date? {
        (try? FileManager.default.attributesOfItem(atPath: plistURL.path))?[.modificationDate] as? Date
    }

    /// How far the registered plan is, or nil when none is registered or it has ended.
    public func runningPlan() -> PlanProgress? {
        guard case .plan(let plan)? = registration()?.job, plan.until > now(),
              let stored = progress.load(), stored.plan == plan, stored.ended == nil else { return nil }
        return stored
    }

    private func register(
        _ job: AgentJob, binary: String, cswap: String, environment: [String: String]
    ) -> Result<String, SwitchAgentError> {
        withLock(for: Self.commandWait) { registerLocked(job, binary: binary, cswap: cswap, environment: environment) }
    }

    private func registerLocked(
        _ job: AgentJob, binary: String, cswap: String, environment: [String: String]
    ) -> Result<String, SwitchAgentError> {
        guard job.until != nil else { return fail("no end time") }
        let state = jobState()
        if let existing = registration(), state == .running || (existing.job?.until ?? .distantPast) > now() {
            return fail("one is already registered: \(existing.text); remove it with `switch-at --cancel`")
        }
        guard state != .unknown else { return fail(Self.noAnswer) }

        do {
            // What is left of one that has ended.
            try removeFileIfPresent()
            if state != .absent, bootOut() != .absent { return fail(Self.notStopped) }
            try FileManager.default.createDirectory(at: launchAgents, withIntermediateDirectories: true)
            try Data().write(to: logURL)
            reports.setAside()
            question.remove()
            progress.remove()
            if case .plan(let plan) = job, let error = progress.save(PlanProgress(plan: plan, startedAt: now())) {
                return fail("could not store the plan: \(error)")
            }
            try writeFile(file(job, binary: binary, cswap: cswap, environment: environment), options: .withoutOverwriting)
        } catch {
            return fail("could not write the LaunchAgent: \(error.localizedDescription)")
        }

        return start(job).flatMapError { error in
            removeFile()
            progress.remove()
            return fail(bootOut() == .absent ? error.message : "\(error.message); \(Self.notStopped)")
        }
    }

    /// Hands the LaunchAgent file to launchd and returns once the job runs, or has already ended.
    private func start(_ job: AgentJob) -> Result<String, SwitchAgentError> {
        let code = run(["bootstrap", "gui/\(uid)", plistURL.path])?.exitCode
        guard code == 0 else { return fail("launchd did not accept the LaunchAgent (launchctl exit code \(code.map(String.init) ?? "none"))") }
        for _ in 0..<Self.polls {
            if !hasFile {
                bootOut()
                return .success("ended at once: \(lastLogLine() ?? "no output")")
            }
            if jobState() == .running { return .success("registered: " + job.announcement) }
            sleep(0.5)
        }
        return fail("launchd did not start the LaunchAgent")
    }

    /// One step for the user: the running plan is stopped, checked again, and replaced.
    /// If anything prevents that, it is started again from where it was.
    private func replaceLocked(
        with plan: SwitchPlan, binary: String, cswap: String, environment: [String: String]
    ) -> Result<String, SwitchAgentError> {
        guard runningPlan() != nil, let oldFile = try? Data(contentsOf: plistURL) else { return fail(Self.nothingToReplace.line) }
        // Two watchers must never run at once, so the old one stops first.
        guard bootOut() == .absent else {
            return fail("could not confirm that the running plan stopped, so nothing was replaced; look at `switch-at --status`")
        }
        guard hasFile else { return fail("the running plan ended by itself just now, so nothing was replaced; the new plan needs a new look") }

        let stored = progress.load()
        func goOn(_ message: String) -> Result<String, SwitchAgentError> {
            if let stored { progress.save(stored) }
            let started = (try? writeFile(oldFile, options: .atomic)) != nil && run(["bootstrap", "gui/\(uid)", plistURL.path])?.exitCode == 0
            return fail("\(message); " + (started ? "the running plan goes on unchanged"
                : "the running plan is still registered but could not be started again; it starts at the next login"))
        }
        guard let old = runningPlan() else { return goOn("the running plan was just ending") }
        // Its `cswap switch` may still finish; only the old plan knows about it.
        if let last = old.attempts.last, !last.finished { return goOn("the running plan was just switching to \(last.to)") }
        guard old.current == plan.steps[0].email else { return goOn("the running plan is now on \(old.current), not on \(plan.steps[0].email)") }
        if let error = plan.reused(from: old) { return goOn(error.message) }

        let asked = try? Data(contentsOf: question.url)
        question.remove()
        reports.setAside()
        reports.write(old.ending(.replaced, at: now()).report)
        let report = reports.setAside()
        let job = AgentJob.plan(plan)
        func undone(_ message: String) -> Result<String, SwitchAgentError> {
            report.map { try? FileManager.default.removeItem(at: $0) }
            if let asked { try? asked.write(to: question.url, options: .atomic) }
            return goOn(message)
        }
        if let error = progress.save(PlanProgress(plan: plan, startedAt: now(), usedBefore: old.left, limitErrors: old.limitErrors)) {
            return undone("could not store the new plan: \(error)")
        }
        do {
            try writeFile(file(job, binary: binary, cswap: cswap, environment: environment), options: .atomic)
        } catch {
            return undone("could not write the LaunchAgent: \(error.localizedDescription)")
        }
        appendToLog("a new plan takes the place of the one before")
        return start(job).flatMapError { error in
            bootOut() == .absent ? undone(error.message) : fail("\(error.message); \(Self.notStopped)")
        }
    }

    /// `estimate` is asked only while a watcher runs.
    public func status(estimate: () -> String? = { nil }) -> String {
        let state = jobState()
        guard let registration = registration() else {
            let last = lastLogLine()
            switch state {
            case .running: return "a switch is still running without its LaunchAgent file; stop it with `switch-at --cancel`" + (last.map { "\nlast line: \($0)" } ?? "")
            case .unknown: return "launchd did not say whether a switch is running" + (last.map { "\nlast line: \($0)" } ?? "")
            case .absent, .stopped:
                let ended = progress.load().flatMap { $0.ended == nil ? nil : $0 }
                return (["nothing is registered" + (last.map { "; the last one ended with:\n  \($0)" } ?? "")]
                    + (ended?.statusLines ?? [])).joined(separator: "\n")
            }
        }
        let text: String
        switch state {
        case .running: text = "registered and running"
        case .stopped: text = "registered, waiting for launchd to start it again"
        case .absent: text = "registered but not running, starts again at the next login"
        case .unknown: text = "registered, but launchd did not say whether it is running"
        }
        let log = registration.log ?? logURL
        var lines = ["\(text): \(registration.text)"]
        if case .plan(let plan)? = registration.job, let stored = progress.load(), stored.plan == plan { lines += stored.statusLines }
        if state == .running, let estimate = estimate() { lines.append(estimate) }
        lines += ["log: \(log.path)", "last line: \(lastLogLine(of: log) ?? "none")"]
        return lines.joined(separator: "\n")
    }

    public func cancel() -> Result<String, SwitchAgentError> {
        withLock(for: Self.commandWait) {
            let registration = registration()
            if registration == nil {
                switch jobState() {
                case .absent: return .success("nothing is registered")
                case .unknown: return fail(Self.noAnswer)
                case .stopped, .running: break
                }
            }
            do {
                try removeFileIfPresent()
            } catch {
                return fail("could not remove \(plistURL.path): \(error.localizedDescription)")
            }
            guard bootOut() == .absent else { return fail(Self.notStopped) }
            recordCancel(registration?.job)
            return .success("cancelled: \(registration?.text ?? "a run without a LaunchAgent file")")
        }
    }

    /// Leaves a report, unless the run had already ended by itself. Only once the run is gone, because it writes the same files.
    /// `job` is nil when its file was already removed; the stored progress then tells whether it was a plan.
    private func recordCancel(_ job: AgentJob?) {
        question.remove()
        let line = "cancelled"
        if let stored = progress.load() {
            guard stored.ended == nil else { return }
            let ended = stored.ending(.cancelled, at: now())
            progress.save(ended)
            reports.write(ended.report)
        } else if case .single(let options)? = job, !reports.hasCurrent {
            reports.write(options.report(line, at: now()))
        } else {
            return
        }
        appendToLog(line)
    }

    private func appendToLog(_ line: String) {
        guard let log = try? FileHandle(forWritingTo: logURL) else { return }
        defer { try? log.close() }
        _ = try? log.seekToEnd()
        try? log.write(contentsOf: Data("\(SwitchAt.timestamp(now())) \(line)\n".utf8))
    }

    /// Ends the registration from inside the run itself. launchd then ends this
    /// process, so the outcome must be logged before.
    ///
    /// The file goes first and needs no lock. `register` may hold the lock while
    /// it waits for this very run, so the wait is short: without the lock the job
    /// stays behind, stopped, and the next command removes it.
    public func finish(reporting report: String? = nil) {
        if let report { reports.write(report) }
        question.remove()
        removeFile()
        _ = withLock(for: Self.finishWait) {
            if !hasFile { bootOut() }
            return .success("")
        }
    }

    // MARK: - Lock

    static let commandWait: TimeInterval = 60
    static let finishWait: TimeInterval = 5
    static let noAnswer = "launchd did not say whether a switch is running; try again"
    static let notStopped = "could not confirm that the switch stopped; it may still be running, so run `switch-at --cancel` again"

    var lockURL: URL { dataRoot.appendingPathComponent("\(label).lock") }

    /// Runs `body` while no other command registers or removes this label.
    private func withLock(for seconds: TimeInterval, _ body: () -> Result<String, SwitchAgentError>) -> Result<String, SwitchAgentError> {
        do {
            try FileManager.default.createDirectory(at: dataRoot, withIntermediateDirectories: true)
        } catch {
            return fail("could not create \(dataRoot.path): \(error.localizedDescription)")
        }
        let file = open(lockURL.path, O_CREAT | O_RDWR | O_CLOEXEC, 0o600)
        guard file >= 0 else { return fail("could not open \(lockURL.path): \(String(cString: strerror(errno)))") }
        // Closing the file releases the lock, and so does the end of the process.
        defer { close(file) }
        let step = 0.25
        for _ in 0..<Int(seconds / step) {
            if flock(file, LOCK_EX | LOCK_NB) == 0 { return body() }
            sleep(step)
        }
        return fail("another `switch-at --background` or `--cancel` is still running; try again")
    }

    // MARK: - LaunchAgent file

    private struct Registration {
        let job: AgentJob?
        let log: URL?

        var text: String { job?.text ?? "a LaunchAgent file that cannot be read" }
    }

    private func file(_ job: AgentJob, binary: String, cswap: String, environment: [String: String]) throws -> Data {
        try PropertyListSerialization.data(
            fromPropertyList: definition(job, binary: binary, cswap: cswap, environment: environment), format: .xml, options: 0)
    }

    private func writeFile(_ data: Data, options: Data.WritingOptions) throws {
        try data.write(to: plistURL, options: options)
        // launchd refuses a file that others can write to.
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: plistURL.path)
    }

    private func definition(
        _ job: AgentJob, binary: String, cswap: String, environment: [String: String]
    ) -> [String: Any] {
        var variables = environment.filter { Self.passedVariables.contains($0.key) }
        variables["PATH"] = "\(URL(fileURLWithPath: cswap).deletingLastPathComponent().path):/usr/bin:/bin:/usr/sbin:/sbin"
        variables["CLAUDE_PLUGIN_DATA"] = dataRoot.path
        variables[Self.labelVariable] = label
        return [
            "Label": label,
            "ProgramArguments": [binary, "switch-at"] + job.arguments,
            "EnvironmentVariables": variables,
            "RunAtLoad": true,
            // Start again after a crash, not after a normal end.
            "KeepAlive": ["SuccessfulExit": false],
            "StandardOutPath": logURL.path,
            "StandardErrorPath": logURL.path,
        ]
    }

    private var hasFile: Bool { FileManager.default.fileExists(atPath: plistURL.path) }

    private func registration() -> Registration? {
        guard hasFile else { return nil }
        let plist = (try? Data(contentsOf: plistURL))
            .flatMap { try? PropertyListSerialization.propertyList(from: $0, format: nil) } as? [String: Any]
        let arguments = (plist?["ProgramArguments"] as? [String] ?? []).dropFirst(2)
        return Registration(job: AgentJob(registered: Array(arguments), now: now()), log: (plist?["StandardOutPath"] as? String).map(URL.init(fileURLWithPath:)))
    }

    private func removeFileIfPresent() throws {
        if hasFile { try FileManager.default.removeItem(at: plistURL) }
    }

    func removeFile() {
        try? removeFileIfPresent()
    }

    private func lastLogLine(of log: URL? = nil) -> String? {
        (try? String(contentsOf: log ?? logURL, encoding: .utf8))?.split(whereSeparator: \.isNewline).last.map(String.init)
    }

    // MARK: - launchd

    private enum JobState { case absent, stopped, running, unknown }
    /// What `launchctl print` exits with when the domain has no such service.
    static let notFound: Int32 = 113

    private func jobState() -> JobState {
        guard let result = run(["print", target]) else { return .unknown }
        switch result.exitCode {
        case 0:
            // Nested sections have their own, deeper indented `state` lines.
            return String(decoding: result.stdout, as: UTF8.self).contains("\n\tstate = running\n") ? .running : .stopped
        case Self.notFound: return .absent
        default: return .unknown
        }
    }

    /// Returns `.absent` only when launchd confirmed that the job is gone.
    /// `bootout` can return before that, and a `bootstrap` in that window fails.
    @discardableResult
    private func bootOut() -> JobState {
        _ = run(["bootout", target])
        var state = jobState()
        for _ in 0..<Self.polls where state == .running || state == .stopped {
            sleep(0.5)
            state = jobState()
        }
        return state
    }

    private func run(_ arguments: [String]) -> CommandResult? {
        try? runner.run(Self.launchctl, arguments, timeout: 10)
    }

    private func fail(_ message: String) -> Result<String, SwitchAgentError> {
        .failure(SwitchAgentError(message: message))
    }
}

extension SwitchAgent {
    /// Runs a registered plan to its end and returns the last line for the log and the report.
    public func run(_ plan: SwitchPlan, with switchAt: SwitchAt, limits: LimitErrorSearch) -> (line: String, report: String) {
        let ended = switchAt.resume(plan, store: progress, limits: limits, ask: question.write)
        return (ended.endLine, ended.report)
    }
}
