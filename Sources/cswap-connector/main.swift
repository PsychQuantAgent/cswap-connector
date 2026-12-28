import CswapCore
import Foundation

let usage = """
usage: cswap-connector <subcommand>

Subcommands:
  session-context   SessionStart hook: print the cswap accounts block as additional context
  stop-failure      StopFailure hook: record cswap's proposed account after a rate limit
  pending-hint      UserPromptSubmit hook: hand a recorded proposal, or the notice of a switch, to Claude once
  switch-notice     PostToolBatch hook: hand the notice of a switch to Claude once
  wait-for-switch   Wait in the background for the switch that lets a stopped session go on; stop-failure starts it
  mcp               Run the read-only stdio MCP server (cswap_usage, cswap_switch_preview)
  switch-at         Switch to a named account once the active one reaches a given usage,
                    or run a plan of several such switches in order
  plan-rules        Record, list and remove the user's rules for switch plans
  usage-update      Read what is new in Claude Code's session logs, for the estimate; the others start it
                    Also removes old versions of this program that nothing uses

switch-at is the only subcommand that switches accounts, and only at the user's request.
Its exit codes are listed below. plan-rules has its own; every other subcommand exits 0.

\(SwitchAt.usage)
"""

func readStdin() -> Data {
    FileHandle.standardInput.readDataToEndOfFile()
}

func pluginDataRoot() -> URL {
    if let dir = ProcessInfo.processInfo.environment["CLAUDE_PLUGIN_DATA"], !dir.isEmpty {
        return URL(fileURLWithPath: dir)
    }
    return homeDirectory()
        .appendingPathComponent(".claude/plugins/data/cswap-connector")
}

func emit(_ text: String) {
    guard !text.isEmpty else { return }
    FileHandle.standardOutput.write(Data((text + "\n").utf8))
}

func agentLabel() -> String {
    ProcessInfo.processInfo.environment[SwitchAgent.labelVariable] ?? SwitchAgent.defaultLabel
}

/// Records every account list that is read, and estimates when the active account runs out.
let tracker = UsageTracker(root: pluginDataRoot(), binary: Bundle.main.executablePath ?? "")

/// Not a hook, so its outcome is its exit code.
func runSwitchAt(_ arguments: [String]) -> Int32 {
    let environment = ProcessInfo.processInfo.environment
    let agent = SwitchAgent(label: agentLabel(), dataRoot: pluginDataRoot())
    let stamped = { (line: String) in emit("\(SwitchAt.timestamp(Date())) \(line)") }
    let reader = Reader(onRead: tracker.record)
    let switchAt = SwitchAt(reader: reader, log: stamped, announce: { notice in
        if let error = NoticeStore(root: pluginDataRoot()).write(notice) { stamped("running sessions are not told about the switch: \(error)") }
    })

    func end(_ outcome: SwitchAtOutcome) -> Int32 {
        if outcome.exit.isError {
            FileHandle.standardError.write(Data("cswap-connector: \(outcome.line)\n".utf8))
        } else {
            stamped(outcome.line)
        }
        return outcome.exit.rawValue
    }
    func report(_ result: Result<String, SwitchAgentError>) -> Int32 {
        switch result {
        case .success(let line): emit(line); return 0
        case .failure(let error): return end(SwitchAtOutcome(exit: .agentFailed, line: error.message))
        }
    }

    /// The programs a LaunchAgent needs, and what to do with them.
    func register(_ body: (_ binary: String, _ cswap: String) -> Result<String, SwitchAgentError>) -> Int32 {
        guard let cswap = ProcessRunner().resolve("cswap")?.path, let binary = Bundle.main.executablePath else {
            return end(SwitchAtOutcome(exit: .cannotRead, line: ReaderFailure.cswapNotFound.message))
        }
        return report(body(binary, cswap))
    }

    let limits = LimitErrorSearch(environment: environment)
    switch SwitchAtCommand.parse(arguments, now: Date()) {
    case .failure(let error):
        return end(SwitchAtOutcome(exit: .badArguments, line: error.message))
    case .success(.help):
        emit(SwitchAt.usage)
        return 0
    case .success(.watch(let options)):
        return end(switchAt.run(options, limits: limits))
    case .success(.register(let options)):
        switch switchAt.check(options) {
        case .failure(let outcome):
            return end(outcome)
        case .success(let checked):
            return register { agent.register(checked, binary: $0, cswap: $1, environment: environment) }
        }
    case .success(.previewPlan(let steps, let until, let interval, let replace)):
        let old = agent.runningPlan()
        if replace, old == nil { return end(SwitchAgent.nothingToReplace) }
        return end(SwitchAt(reader: reader, log: emit).preview(steps: steps, until: until, interval: interval, replacing: replace ? old : nil))
    case .success(.registerPlan(let plan, let replace)):
        let old = agent.runningPlan()
        if replace, old == nil { return end(SwitchAgent.nothingToReplace) }
        switch switchAt.check(plan, replacing: replace ? old : nil) {
        case .failure(let outcome):
            return end(outcome)
        case .success(let text):
            emit(text)
            return register { agent.register(plan, replace: replace, binary: $0, cswap: $1, environment: environment) }
        }
    case .success(.resume(let options)):
        let outcome = switchAt.resume(options, until: options.until ?? .distantPast, since: agent.registeredAt ?? Date(), limits: limits)
        stamped(outcome.line)
        agent.finish(reporting: options.report(outcome.line, at: Date()))
        // launchd starts it again after any other exit code.
        return 0
    case .success(.resumePlan(let plan)):
        let ended = agent.run(plan, with: switchAt, limits: limits)
        stamped(ended.line)
        agent.finish(reporting: ended.report)
        return 0
    case .success(.status):
        emit(agent.status(estimate: tracker.statusLine))
        return 0
    case .success(.cancel):
        return report(agent.cancel())
    }
}

let environment = ProcessInfo.processInfo.environment
let noticeHook = SwitchNoticeHook(root: pluginDataRoot(), environment: environment)
let arguments = CommandLine.arguments.dropFirst()
switch arguments.first {
case "session-context":
    noticeHook.sessionStarted()
    let read = { @Sendable (accounts: [Account]) in
        tracker.record(accounts)
        noticeHook.showedAccounts(accounts, session: environment["CLAUDE_CODE_SESSION_ID"])
    }
    emit(SessionContext.output(
        reader: Reader(onRead: read), reports: EndReports(root: pluginDataRoot(), label: agentLabel()),
        question: PlanQuestion(root: pluginDataRoot(), label: agentLabel()), tracker: tracker))
case "stop-failure":
    let input = HookInput.read(from: readStdin())
    // First, because cswap can take seconds and this hook has eight.
    noticeHook.stopped(input, start: SwitchNoticeHook.startWaiting(binary: Bundle.main.executablePath ?? ""))
    emit(StopFailureHook.handle(error: input.error, sessionID: input.sessionID, reader: Reader(), store: PendingStore(root: pluginDataRoot())))
case "pending-hint":
    let input = HookInput.read(from: readStdin())
    if let blocked = noticeHook.secondStart(input) {
        emit(blocked)
        break
    }
    emit(noticeHook.beforePrompt(input))
    emit(PendingHintHook.handle(sessionID: input.sessionID, store: PendingStore(root: pluginDataRoot()),
                                question: PlanQuestion(root: pluginDataRoot(), label: agentLabel())))
case "switch-notice":
    // The wrapper has read the start of the input, to see whether a program is needed at all.
    emit(noticeHook.afterTools(HookInput.read(from: Data((arguments.dropFirst().first ?? "").utf8) + readStdin())))
case "wait-for-switch":
    SwitchNoticeHook.wait(root: pluginDataRoot(), id: arguments.dropFirst().first ?? "", environment: environment)
case "mcp":
    await MCPServer.run(tracker)
case "usage-update":
    UsageTracker.update(root: pluginDataRoot(), environment: ProcessInfo.processInfo.environment)
    // Here because no hook waits long for this process, and it runs at session starts, not at prompts.
    ProgramVersions(agent: SwitchAgent(label: agentLabel(), dataRoot: pluginDataRoot())).removeUnused()
case "plan-rules":
    let outcome = RecordedRules(root: pluginDataRoot()).run(Array(arguments.dropFirst()), now: Date())
    if outcome.exit.isError {
        FileHandle.standardError.write(Data("cswap-connector: \(outcome.line)\n".utf8))
    } else {
        emit(outcome.line)
    }
    exit(outcome.exit.rawValue)
case "switch-at":
    exit(runSwitchAt(Array(arguments.dropFirst())))
case "--help", "-h", "help", nil:
    print(usage)
default:
    FileHandle.standardError.write(Data("unknown subcommand\n\(usage)\n".utf8))
}
// Hooks must never block a session, so everything except switch-at and plan-rules exits 0.
exit(0)
