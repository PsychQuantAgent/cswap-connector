import Foundation
import Testing
@testable import CswapCore

/// What each hook does with a notice.
struct SwitchNoticeHookTests {
    let root = temporaryDirectory()
    var notices: NoticeStore { NoticeStore(root: root) }
    var stopped: StoppedSession.Store { StoppedSession.Store(root: root, process: 4242) }
    var hook: SwitchNoticeHook { SwitchNoticeHook(notices: notices, stopped: stopped, pending: PendingStore(root: root)) }
    var transcript: URL { root.appendingPathComponent("projects/s1.jsonl") }

    func input(agent: String? = nil, prompt: String? = nil, session: String = "s1") -> HookInput {
        HookInput(sessionID: session, error: nil, agentID: agent, transcriptPath: transcript.path, prompt: prompt)
    }

    func agentLog(_ id: String, created: Date) throws {
        let folder = transcript.deletingPathExtension().appendingPathComponent("subagents")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("agent-\(id).jsonl")
        try Data().write(to: file)
        try FileManager.default.setAttributes([.creationDate: created], ofItemAtPath: file.path)
    }

    // MARK: - After tool calls

    @Test func `A working session gets the notice as context after its next tool calls, once`() throws {
        notices.write(notice())
        let output = hook.afterTools(input(), now: start + 60)
        let object = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: [String: String]])
        #expect(object == ["hookSpecificOutput": ["hookEventName": "PostToolBatch", "additionalContext": notice().text(agents: false)]])
        #expect(hook.afterTools(input(), now: start + 61).isEmpty)
        #expect(hook.beforePrompt(input(prompt: "go"), now: start + 62).isEmpty)
    }

    @Test func `A session that has started agents is also told what stopped agents need, its agents are not`() throws {
        try agentLog("x7", created: start - 60)
        notices.write(notice())
        #expect(hook.afterTools(input(), now: start).contains("only after a message from this session"))
        let agent = hook.afterTools(input(agent: "x7"), now: start)
        #expect(agent.contains("nothing needs to be done"))
        #expect(!agent.contains("only after a message"))
    }

    @Test func `An agent that started after the switch is not told about it`() throws {
        try agentLog("x7", created: start + 10)
        notices.write(notice())
        #expect(hook.afterTools(input(agent: "x7"), now: start + 60).isEmpty)
        #expect(FileManager.default.fileExists(atPath: notices.currentFile.deletingLastPathComponent().appendingPathComponent("seen-s1.x7").path))
    }

    // MARK: - Before a prompt

    @Test func `An idle session gets the notice with its next prompt`() {
        notices.write(notice())
        #expect(hook.beforePrompt(input(prompt: "go"), now: start + 3600) == notice().text(agents: false))
        #expect(hook.beforePrompt(input(prompt: "go"), now: start + 3601).isEmpty)
    }

    @Test func `The message that wakes a session is not repeated by a notice`() {
        notices.write(notice())
        #expect(hook.beforePrompt(input(prompt: notice().textToContinue), now: start + 300).isEmpty)
        #expect(hook.beforePrompt(input(prompt: "go"), now: start + 301).isEmpty)
    }

    @Test func `A switch after the one in the message is still told`() {
        let next = notice(at: start + 200, from: b, to: "c@example.com")
        notices.write(next)
        stopped.save(StoppedSession(id: "w", at: start - 60, limits: notice().limits, sent: start + 190))
        #expect(hook.beforePrompt(input(prompt: notice().textToContinue), now: start + 300) == next.text(agents: false))
    }

    @Test func `A message that names the account of the current notice counts as told, whichever account it says was left`() {
        notices.write(notice(at: start + 200, from: b, to: "c@example.com"))
        let message = notice(at: start + 200, to: "c@example.com", why: nil).textToContinue
        #expect(hook.beforePrompt(input(prompt: message), now: start + 300).isEmpty)
        #expect(hook.beforePrompt(input(prompt: "go"), now: start + 301).isEmpty)
    }

    @Test func `Any prompt ends the wait of a stopped session`() {
        stopped.save(StoppedSession(id: "w", at: start, limits: notice().limits))
        #expect(hook.beforePrompt(input(prompt: "go"), now: start + 60).isEmpty)
        #expect(stopped.load() == nil)
    }

    @Test func `A message that did not arrive is reported with the next prompt`() {
        notices.write(notice())
        stopped.save(StoppedSession(id: "w", at: start - 60, limits: notice().limits, sent: start + 200))
        let text = hook.beforePrompt(input(prompt: "go"), now: start + 900)
        #expect(text.contains("could not wake this session"))
        #expect(stopped.load() == nil)
    }

    @Test func `A message that did not arrive is reported without a notice to show too`() {
        for setUp in [
            {}, // no notice
            { self.notices.write(notice(at: start - 6 * 3600)) }, // expired
            { self.notices.write(notice()); _ = self.hook.afterTools(self.input(), now: start) }, // seen already
        ] {
            setUp()
            stopped.save(StoppedSession(id: "w", at: start - 60, limits: notice().limits, sent: start + 200))
            let text = hook.beforePrompt(input(prompt: "go"), now: start + 900)
            #expect(text.hasPrefix("The cswap-connector plugin could not wake this session"))
            #expect(!text.contains("cswap account change:"))
            #expect(hook.beforePrompt(input(prompt: "go"), now: start + 901).isEmpty)
        }
    }

    /// Of the limit that stopped the session, as in `notice()`.
    private let reset = start + 6 * 3600
    private let continuation = "Your claude.ai usage limit has reset. Continue the task you were working on when the limit was reached; do not repeat work that is already complete."

    @Test func `Claude Code does not start the task again at the reset after the message did`() {
        notices.write(notice())
        stopped.save(StoppedSession(id: "w", at: start - 60, limits: notice().limits, sent: start + 200))
        _ = hook.beforePrompt(input(prompt: notice().textToContinue), now: start + 201)
        #expect(!hook.beforePrompt(input(prompt: "go"), now: start + 300).contains("could not wake"))
        let answer = hook.secondStart(input(prompt: continuation), now: reset)
        #expect(answer?.contains(#""decision":"block""#) == true)
        #expect(answer?.contains("suppressOriginalPrompt") == true)
        #expect(hook.secondStart(input(prompt: continuation), now: reset) == nil)
    }

    @Test func `Claude Code goes on at the reset when no message arrived, or after another stop`() {
        #expect(hook.secondStart(input(prompt: continuation), now: reset) == nil)
        stopped.save(StoppedSession(id: "w", at: start - 60, limits: notice().limits, sent: start + 200))
        #expect(hook.secondStart(input(prompt: continuation), now: reset) == nil)
        // Also a stop whose text names no limit that is known here.
        _ = hook.beforePrompt(input(prompt: notice().textToContinue), now: start + 201)
        hook.stopped(HookInput(sessionID: "s1", error: "rate_limit", lastAssistantMessage: "another limit"), now: start + 400) { _ in Issue.record("started") }
        #expect(hook.secondStart(input(prompt: continuation), now: reset) == nil)
    }

    @Test func `Before the reset the same words are a prompt of the user`() {
        notices.write(notice())
        stopped.save(StoppedSession(id: "w", at: start - 60, limits: notice().limits, sent: start + 200))
        _ = hook.beforePrompt(input(prompt: notice().textToContinue), now: start + 201)
        #expect(hook.secondStart(input(prompt: continuation), now: reset - LimitErrors.tolerance - 1) == nil)
        #expect(hook.secondStart(input(prompt: continuation), now: reset - LimitErrors.tolerance) != nil)
    }

    @Test func `Only the prompt of Claude Code is held back`() {
        stopped.save(StoppedSession(id: "w", at: start - 60, limits: notice().limits, sent: start + 200))
        _ = hook.beforePrompt(input(prompt: notice().textToContinue), now: start + 201)
        #expect(hook.secondStart(input(prompt: "go"), now: reset) == nil)
        #expect(hook.secondStart(input(prompt: nil), now: reset) == nil)
        #expect(hook.secondStart(input(prompt: continuation), now: reset) != nil)
    }

    // spectra-scenario: switch-notice / Proposed, then switched / Before, just after and long after
    @Test func `A proposal from before the switch is dropped, one from after it stays`() throws {
        for (after, kept) in [(-600.0, false), (60, false), (600, true)] {
            let (r, _) = reader(auto: .result(0, Fixture.text("dryrun_switch.jsonl")))
            let pending = PendingStore(root: root)
            _ = StopFailureHook.handle(error: "rate_limit", sessionID: "s1", reader: r, store: pending, now: start + after)
            notices.write(notice())
            _ = hook.beforePrompt(input(prompt: "go"), now: start + 700)
            #expect(FileManager.default.fileExists(atPath: pending.pendingURL("s1").path) == kept, "\(after)")
        }
    }

    // MARK: - Session start

    @Test func `A session that starts after the switch and sees the new account does not get the notice`() {
        notices.write(notice())
        hook.showedAccounts(accounts(usage(100, active: b)), session: "s1", now: start + 60)
        #expect(hook.afterTools(input(), now: start + 61).isEmpty)
    }

    @Test func `A session whose accounts were read before the switch still gets it`() {
        notices.write(notice())
        hook.showedAccounts(accounts(usage(100, active: a)), session: "s1", now: start + 1)
        #expect(!hook.afterTools(input(), now: start + 61).isEmpty)
    }

    // MARK: - Stopped by a limit

    func failure(_ text: String?, agent: String? = nil, details: String? = nil) -> HookInput {
        HookInput(sessionID: "s1", error: "rate_limit", errorDetails: details, lastAssistantMessage: text, agentID: agent)
    }

    @Test func `A session stopped by a weekly or 5-hour limit starts one waiting process`() throws {
        var started: [String] = []
        let limit = FakeLogs.limitText(resets: start + 6 * 3600)
        hook.stopped(failure(limit), now: start) { started.append($0) }
        #expect(stopped.load() == StoppedSession(id: started[0], at: start, limits: LimitErrors(weekly: [start + 6 * 3600])))
        // Stopped again: the process of the first stop finds another id and ends.
        hook.stopped(failure(limit), now: start + 60) { started.append($0) }
        #expect(started.count == 2 && started[0] != started[1])
        #expect(stopped.load()?.id == started[1])
    }

    @Test func `Agents, other errors and sessions without an inbox start nothing`() {
        let limit = FakeLogs.limitText(resets: start + 6 * 3600)
        let without = SwitchNoticeHook(notices: notices, stopped: nil, pending: PendingStore(root: root))
        without.stopped(failure(limit), now: start) { _ in Issue.record("started") }
        for input in [failure(limit, agent: "x7"), failure("API Error: Rate limit reached"), failure(nil), HookInput(sessionID: "s1", error: "server_error", lastAssistantMessage: limit)] {
            hook.stopped(input, now: start) { _ in Issue.record("started") }
        }
        #expect(stopped.load() == nil)
    }
}
