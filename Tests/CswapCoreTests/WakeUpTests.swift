import Foundation
import Testing
@testable import CswapCore

/// The waiting process of a stopped session, with a clock that only its sleep moves. Nothing is sent to a real session.
final class WakeUpTests {
    let root = temporaryDirectory()
    var notices: NoticeStore { NoticeStore(root: root) }
    var stopped: StoppedSession.Store { StoppedSession.Store(root: root, process: 4242) }
    var clock = start
    var sleeps: [TimeInterval] = []
    var sent: [(text: String, at: Date)] = []
    var running = true
    var events: [(at: Date, does: () -> Void)] = []

    /// Runs `body` once the clock has reached `minutes` after `start`.
    func after(_ minutes: Double, _ body: @escaping () -> Void) { events.append((start + minutes * 60, body)) }

    func wait(delay: TimeInterval = 180, by limits: LimitErrors? = nil) {
        stopped.save(StoppedSession(id: "w", at: clock, limits: limits ?? notice().limits))
        WakeUp(stopped: stopped, notices: notices, id: "w", delay: delay, isRunning: { self.running }, now: { self.clock }, sleep: { seconds in
            self.sleeps.append(seconds)
            self.clock += seconds
            let due = self.events.filter { $0.at <= self.clock }
            self.events.removeAll { $0.at <= self.clock }
            due.forEach { $0.does() }
        }, send: { self.sent.append(($0, self.clock)) }).run()
    }

    @Test func `After the switch the session is told once to go on, some minutes later`() {
        after(10) { self.notices.write(notice(at: self.clock)) }
        wait()
        #expect(sent.map(\.text) == [notice(at: start + 600).textToContinue])
        #expect(sent[0].at == start + 600 + 180)
        #expect(stopped.load()?.sent == sent[0].at, "the next prompt can tell whether it arrived")
        #expect(sleeps.allSatisfy { $0 <= WakeUp.interval })
    }

    // spectra-scenario: switch-notice / A second switch before the message / The account in use now is named
    @Test func `After a second switch the message names the account in use now, and the one that stopped the session`() throws {
        after(10) { self.notices.write(notice(at: self.clock)) }
        after(12) { self.notices.write(notice(at: self.clock, from: b, to: "c@example.com", why: "b@example.com had used 99%", weekly: start + 90 * 3600)) }
        wait()
        #expect(sent.count == 1 && sent[0].at == start + 600 + 180)
        let text = try #require(sent.first?.text)
        #expect(text.contains("changed from a@example.com to c@example.com at \(SwitchAt.timestamp(start + 720));"))
        #expect(text.contains("stopped by the limit of a@example.com and can go on with c@example.com now"))
        #expect(!text.contains(b))
    }

    @Test func `A switch back to the account whose limit stopped it does not wake, the next one away from it does`() {
        after(10) { self.notices.write(notice(at: self.clock)) }
        after(12) { self.notices.write(notice(at: self.clock, from: b, to: a, weekly: start + 90 * 3600)) }
        after(30) { self.notices.write(notice(at: self.clock, to: "c@example.com")) }
        wait()
        #expect(sent.map(\.at) == [start + 1800 + 180])
        #expect(sent.first?.text.contains("can go on with c@example.com now") == true)
    }

    // spectra-scenario: switch-notice / The session goes on by itself / At the last moment
    @Test func `A prompt right before the message keeps it away, and a newer stop stays`() {
        for newer in [nil, StoppedSession(id: "newer", at: start + 700, limits: notice().limits)] {
            notices.write(notice(at: start))
            stopped.save(StoppedSession(id: "w", at: start, limits: notice().limits))
            clock = start
            // Its last look at the clock comes after it has read the file.
            var looks = 0
            WakeUp(stopped: stopped, notices: notices, id: "w", delay: 0, isRunning: { true }, now: {
                looks += 1
                if looks == 3 { if let newer { self.stopped.save(newer) } else { self.stopped.remove() } }
                return self.clock
            }, sleep: { self.clock += $0 }, send: { self.sent.append(($0, self.clock)) }).run()
            #expect(sent.isEmpty && stopped.load() == newer, "\(looks)")
        }
    }

    @Test func `While a hook changes the file, no message is sent`() {
        notices.write(notice(at: start))
        stopped.save(StoppedSession(id: "w", at: start, limits: notice().limits))
        let hook = stopped
        hook.changing {
            WakeUp(stopped: stopped, notices: notices, id: "w", delay: 0, isRunning: { self.sleeps.isEmpty }, now: { self.clock },
                   sleep: { self.sleeps.append($0) }, send: { self.sent.append(($0, self.clock)) }).run()
            #expect(sent.isEmpty && sleeps == [1])
        }
    }

    @Test func `A session stopped just after the switch, still on the old login, is woken too`() {
        notices.write(notice(at: start - 100))
        wait()
        #expect(sent.count == 1)
    }

    @Test(arguments: [
        LimitErrors(weekly: [start + 7 * 3600]), // another account
        LimitErrors(session: [start + 6 * 3600]), // another window
    ])
    func `Another limit than that of the account that was left does not wake`(limits: LimitErrors) {
        after(10) { self.notices.write(notice(at: self.clock)) }
        wait(by: limits)
        #expect(sent.isEmpty)
        #expect(stopped.load() == nil)
    }

    @Test func `A 5-hour limit wakes too`() {
        after(10) { self.notices.write(notice(at: self.clock, session: start + 2 * 3600)) }
        wait(by: LimitErrors(session: [start + 2 * 3600]))
        #expect(sent.count == 1)
    }

    @Test func `A switch long before the stop does not wake`() {
        notices.write(notice(at: start - 600))
        wait()
        #expect(sent.isEmpty)
    }

    @Test func `Without a switch it ends before the reset, when Claude Code goes on by itself`() {
        wait()
        #expect(sent.isEmpty)
        #expect(clock < start + 6 * 3600)
        #expect(stopped.load() == nil)
    }

    @Test func `A switch right before the reset wakes nobody`() {
        after(6 * 60 - 3) { self.notices.write(notice(at: self.clock)) }
        wait()
        #expect(sent.isEmpty)
    }

    enum End: CaseIterable { case goesOn, stoppedAgain, ended }

    @Test(arguments: End.allCases)
    func `It ends when the session goes on, is stopped again, or has ended`(end: End) {
        after(10) { self.notices.write(notice(at: self.clock)) }
        after(11) {
            switch end {
            case .goesOn: self.stopped.remove()
            case .stoppedAgain: self.stopped.save(StoppedSession(id: "new", at: self.clock, limits: LimitErrors()))
            case .ended: self.running = false
            }
        }
        wait()
        #expect(sent.isEmpty)
        #expect(clock <= start + 11 * 60 + WakeUp.interval)
        #expect(stopped.load()?.id == (end == .stoppedAgain ? "new" : nil))
    }

    @Test func `The wake-ups are spread over five minutes, from two minutes on`() {
        let delays = (0..<200).map { _ in WakeUp.randomDelay() }
        #expect(delays.allSatisfy { (120...420).contains($0) })
        #expect(delays.max()! - delays.min()! > 120)
    }

    // MARK: - The inbox

    /// Listens on a socket and returns what one connection sent.
    @Test func `The message goes to the socket of the session, after its token`() throws {
        let path = "/tmp/cswap-test-\(UInt32.random(in: 0...UInt32.max)).sock"
        let listener = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(listener); unlink(path) }
        #expect(SessionInbox.withAddress(path) { bind(listener, $0, $1) } == 0)
        #expect(listen(listener, 1) == 0)
        let inbox = try #require(SessionInbox(environment: ["CLAUDE_CODE_MESSAGING_SOCKET": path, "CLAUDE_CODE_MESSAGING_TOKEN": "t\"1"]))
        inbox.send("go \"on\"\nnow")

        let connection = accept(listener, nil, nil)
        let received = FileHandle(fileDescriptor: connection, closeOnDealloc: true).readDataToEndOfFile()
        let lines = try received.split(separator: UInt8(ascii: "\n")).map { try #require(JSONSerialization.jsonObject(with: $0) as? NSDictionary) }
        #expect(lines == [["type": "auth", "token": "t\"1"], ["type": "user", "message": ["role": "user", "content": "go \"on\"\nnow"]]])
    }

    @Test func `A socket that is gone, or a path that is too long, is not an error`() {
        for path in ["/tmp/cswap-test-none.sock", "/tmp/" + String(repeating: "x", count: 200)] {
            SessionInbox(environment: ["CLAUDE_CODE_MESSAGING_SOCKET": path, "CLAUDE_CODE_MESSAGING_TOKEN": "t"])?.send("x")
        }
        #expect(SessionInbox(environment: [:]) == nil)
    }
}
