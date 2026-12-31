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
  mcp               Run the stdio MCP server; its tools show the accounts, cswap's switch settings and the queue, and change the queue
  queue             Show and change the queue of accounts, and switch to one after the user agreed
  queue-ask         Stop hook: show the user one line when the queue has a question
  queue-step        One look of a queue that goes on without an answer; launchd starts it
  switch-at         Switch to a named account once the active one reaches a given usage
  plan-rules        Record, list and remove the user's rules for the queue
  usage-update      Read what is new in Claude Code's session logs, for the estimate; the others start it
                    Also removes old versions of this program that nothing uses

Only switch-at, `queue switch` and queue-step switch accounts, and only as the user has agreed.
The exit codes of queue and switch-at are listed below. plan-rules has its own; every other
subcommand exits 0.

\(QueueCommand.usage)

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

/// Records every account list that is read, and estimates when the active account runs out.
let tracker = UsageTracker(root: pluginDataRoot(), binary: Bundle.main.executablePath ?? "")

func queueSwitch() -> QueueSwitch {
    QueueSwitch(dataRoot: pluginDataRoot(), environment: ProcessInfo.processInfo.environment, reader: Reader(onRead: tracker.record))
}

/// For the subcommands that are not hooks: an error goes to stderr, and the outcome is the exit code.
func end(_ outcome: SwitchAtOutcome, stamped: Bool = false) -> Int32 {
    if outcome.exit.isError {
        FileHandle.standardError.write(Data("cswap-connector: \(outcome.line)\n".utf8))
    } else {
        emit(stamped ? "\(SwitchAt.timestamp(Date())) \(outcome.line)" : outcome.line)
    }
    return outcome.exit.rawValue
}

func runSwitchAt(_ arguments: [String]) -> Int32 {
    let stamped = { (line: String) in emit("\(SwitchAt.timestamp(Date())) \(line)") }
    // A name with changed numbers is refused once: the queue gets the new ones.
    let update = queueSwitch().updater()
    let switchAt = SwitchAt(reader: Reader(onRead: { tracker.record($0); update($0) }), log: stamped, store: QueueStore(environment: ProcessInfo.processInfo.environment), announce: { notice in
        if let error = NoticeStore(root: pluginDataRoot()).write(notice) { stamped("running sessions are not told about the switch: \(error)") }
    })
    switch SwitchAtCommand.parse(arguments, now: Date()) {
    case .failure(let error): return end(SwitchAtOutcome(exit: .badArguments, line: error.message))
    case .success(.help): return end(SwitchAtOutcome(exit: .switched, line: SwitchAt.usage))
    case .success(.watch(let options)):
        return end(switchAt.run(options, limits: LimitErrorSearch(environment: ProcessInfo.processInfo.environment)), stamped: true)
    case .success(.register(let options)):
        if let there = queueSwitch().registered() { return end(there) }
        switch switchAt.check(options) {
        case .failure(let outcome): return end(outcome, stamped: true)
        case .success(let options): return end(queueSwitch().register(options))
        }
    case .success(.status): return end(SwitchAtOutcome(exit: .switched, line: queueSwitch().status(estimate: tracker.statusLine)))
    case .success(.cancel): return end(queueSwitch().cancel())
    }
}

let environment = ProcessInfo.processInfo.environment
unsetenv(SwitchNoticeHook.tokenVariable)
let hints = QueueHints(dataRoot: pluginDataRoot(), environment: environment)
let noticeHook = SwitchNoticeHook(root: pluginDataRoot(), environment: environment)
let arguments = CommandLine.arguments.dropFirst()
switch arguments.first {
case "session-context":
    noticeHook.sessionStarted()
    let update = queueSwitch().updater()
    let read = { @Sendable (accounts: [Account]) in
        tracker.record(accounts)
        update(accounts)
        noticeHook.showedAccounts(accounts, session: environment["CLAUDE_CODE_SESSION_ID"])
    }
    emit(SessionContext.output(
        reader: Reader(onRead: read), reports: EndReports(root: pluginDataRoot(), label: OldRegistration.label(environment)),
        queue: hints, tracker: tracker))
case "stop-failure":
    let input = HookInput.read(from: readStdin())
    // First, because cswap can take seconds and this hook has eight.
    noticeHook.stopped(input, start: SwitchNoticeHook.startWaiting(binary: Bundle.main.executablePath ?? "", environment: environment))
    emit(StopFailureHook.handle(error: input.error, sessionID: input.sessionID, reader: Reader(), store: PendingStore(root: pluginDataRoot()), queue: hints))
case "pending-hint":
    let input = HookInput.read(from: readStdin())
    if let blocked = noticeHook.secondStart(input) {
        emit(blocked)
        break
    }
    emit(noticeHook.beforePrompt(input))
    emit(PendingHintHook.handle(sessionID: input.sessionID, prompt: input.prompt, store: PendingStore(root: pluginDataRoot()), queue: hints))
case "switch-notice":
    emit(noticeHook.afterTools(HookInput.read(from: readStdin())))
case "queue-ask":
    emit(QueueAskHook(dataRoot: pluginDataRoot(), environment: environment, reader: Reader(onRead: tracker.record)).handle(HookInput.read(from: readStdin())))
case "queue-step":
    queueSwitch().runStep()
case "wait-for-switch":
    SwitchNoticeHook.wait(root: pluginDataRoot(), id: arguments.dropFirst().first ?? "", input: readStdin(), environment: environment)
case "mcp":
    await MCPServer.run(tracker)
case "usage-update":
    UsageTracker.update(root: pluginDataRoot(), environment: ProcessInfo.processInfo.environment)
    // Here because no hook waits long for this process, and it runs at session starts, not at prompts.
    let queue = queueSwitch()
    queue.refreshAgent()
    queue.removeUnusedVersions()
case "plan-rules":
    exit(end(RecordedRules(root: pluginDataRoot()).run(Array(arguments.dropFirst()), now: Date())))
case "queue":
    exit(end(queueSwitch().run(Array(arguments.dropFirst()))))
case "switch-at":
    exit(runSwitchAt(Array(arguments.dropFirst())))
case "--help", "-h", "help", nil:
    print(usage)
default:
    FileHandle.standardError.write(Data("unknown subcommand\n\(usage)\n".utf8))
}
// Hooks must never block a session, so everything except queue, switch-at and plan-rules exits 0.
exit(0)
