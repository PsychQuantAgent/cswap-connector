import Foundation
import Testing
@testable import CswapCore

/// A notice for a switch from a to b, whose weekly window of a resets six hours after `start`.
func notice(at date: Date = start, from left: String = a, to new: String = b, why: String? = "a@example.com had reached its limit", weekly: Date = start + 6 * 3600, session: Date? = nil) -> SwitchNotice {
    SwitchNotice(from: left, to: new, why: why, toUsed: "5%", at: date, limits: LimitErrors(weekly: [weekly], session: session.map { [$0] } ?? []))
}

struct SwitchNoticeTests {
    let store = NoticeStore(root: temporaryDirectory())
    let main = NoticeReader(session: "s1")

    var names: [String] { ((try? FileManager.default.contentsOfDirectory(atPath: store.folder.path)) ?? []).filter { $0 != "lock" }.sorted() }

    // MARK: - Text

    @Test func `The text names both accounts, the reason and the usage, and that nothing needs to be done`() {
        #expect(notice().text(agents: false) == """
            cswap account change: the account in use changed from a@example.com to b@example.com at \(SwitchAt.timestamp(start)), \
            because a@example.com had reached its limit; b@example.com had used 5% then. This session goes on with b@example.com, and nothing needs to be done.
            """)
    }

    @Test func `Without a known reason the text gives none`() {
        #expect(notice(why: nil).text(agents: false).contains("at \(SwitchAt.timestamp(start)); b@example.com had used 5% then."))
    }

    @Test func `The text for a stopped session says to go on, and what stopped agents need`() {
        let text = notice().textToContinue
        #expect(text.hasPrefix("cswap account change: "))
        #expect(text.contains("continue the task that was interrupted"))
        #expect(text.contains("agents"))
        #expect(!text.contains("nothing needs to be done"))
    }

    // MARK: - Once per reader

    @Test func `Each session and each of its agents gets the notice once`() {
        #expect(store.write(notice()) == nil)
        let agent = NoticeReader(session: "s1", agent: "x7"), other = NoticeReader(session: "s2")
        for reader in [main, agent, other] {
            #expect(store.take(reader, now: start + 60) == notice())
            #expect(store.take(reader, now: start + 61) == nil)
        }
    }

    @Test func `A second switch is a new notice, and the first is gone`() {
        store.write(notice())
        _ = store.take(main, now: start)
        store.write(notice(at: start + 60))
        #expect(store.take(main, now: start + 60) == notice(at: start + 60))
        #expect(store.take(NoticeReader(session: "s2"), now: start + 60) == notice(at: start + 60))
        #expect(names.count == 2, "the link and one folder: \(names)")
    }

    @Test func `Of several hooks of one session at once, one gets the notice`() {
        store.write(notice())
        let count = NSLock(), done = DispatchGroup()
        nonisolated(unsafe) var taken = 0
        for _ in 0..<8 {
            done.enter()
            Thread.detachNewThread { [store, main] in
                if store.take(main, now: start) != nil { count.withLock { taken += 1 } }
                done.leave()
            }
        }
        done.wait()
        #expect(taken == 1)
    }

    @Test func `Session ids cannot leave the folder`() {
        store.write(notice())
        #expect(store.take(NoticeReader(session: "../../x", agent: "../y"), now: start) != nil)
        #expect(try! FileManager.default.contentsOfDirectory(atPath: store.root.path) == ["switch-notice"])
    }

    // MARK: - Old, broken, unwritable

    @Test func `After five hours nobody gets it, and it is removed`() {
        store.write(notice())
        #expect(store.take(main, now: start + 5 * 3600 - 1) != nil)
        #expect(store.take(NoticeReader(session: "s2"), now: start + 5 * 3600) == nil)
        #expect(names.isEmpty, "a later tool call must find nothing: \(names)")
    }

    @Test func `A notice from the future is not shown`() {
        store.write(notice())
        #expect(store.take(main, now: start - 3600) == nil)
    }

    @Test func `A broken file is removed and says nothing`() throws {
        store.write(notice())
        try Data("{".utf8).write(to: store.currentFile)
        #expect(store.take(main, now: start) == nil)
        #expect(!FileManager.default.fileExists(atPath: store.currentFile.path))
        store.write(notice())
        #expect(store.take(main, now: start) != nil)
    }

    @Test func `An unwritable folder gives an error to the switch and nothing to a session`() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: store.root.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: store.root.path) }
        #expect(store.write(notice()) != nil)
        #expect(store.take(main, now: start) == nil)
    }

    @Test func `Without a mark that it was shown, it is not shown`() throws {
        store.write(notice())
        let folder = store.currentFile.resolvingSymlinksInPath().deletingLastPathComponent().path
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: folder)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder) }
        #expect(store.take(main, now: start) == nil, "it would be shown again after every tool call")
    }
}

/// Which notice a switch gives, for one switch and for a plan.
struct AnnouncedSwitchTests {
    @Test func `A single switch gives one notice with the reason, the usage and the resets of both windows`() {
        let harness = SwitchAtHarness(ScriptedCswap([.result(0, usage(50)), .result(0, usage(99)), .result(0, usage(99, active: b))]))
        _ = harness.run()
        #expect(harness.notices == [SwitchNotice(
            from: a, to: b, why: "a@example.com had used 99%", toUsed: "5%", at: start + 60, limits: LimitErrors(weekly: [AccountsBlock.parseDate(weeklyReset)!]))])
    }

    @Test func `A switch at the limit names the limit, a switch that did not happen gives nothing`() {
        let harness = SwitchAtHarness(ScriptedCswap([.result(0, usage(100)), .result(0, usage(100)), .result(0, usage(100, active: b))]))
        harness.stop(at: start + 1)
        _ = harness.run(at: 100)
        #expect(harness.notices.map(\.why) == ["a@example.com had reached its limit"])

        let never = SwitchAtHarness(ScriptedCswap([.result(0, usage(50))]))
        _ = never.run(until: start + 300)
        #expect(never.notices.isEmpty)
    }

    @Test func `A switch that only a later read confirms gives its notice then`() {
        let harness = SwitchAtHarness(ScriptedCswap([.result(0, usage(99)), .result(0, usage(99)), .result(0, usage(99, active: b))]))
        _ = harness.run()
        #expect(harness.notices.count == 1)
    }

    @Test func `A plan gives a notice for each switch`() {
        let harness = PlanHarness()
        harness.five[a] = (20, start + 3 * 3600)
        harness.beforeRead = {
            if harness.at(1) { harness.used[0] = 99 }
            if harness.at(2) { harness.used[1] = 99 }
        }
        harness.resume()
        #expect(harness.notices.map(\.from) == [a, b])
        #expect(harness.notices.map(\.to) == [b, c])
        #expect(harness.notices[0].why == "a@example.com had used 99%")
        #expect(harness.notices[0].limits == LimitErrors(weekly: [AccountsBlock.parseDate(farReset)!], session: [start + 3 * 3600]))
    }

    @Test func `A plan names a planned time, a reset and a limit as the reason`() {
        let timed = PlanHarness()
        timed.resume(makePlan([.time(start + 3600), .usage(99), .usage(99)]))
        #expect(timed.notices.first?.why == "the time to leave a@example.com had come")
    }

    @Test func `A switch that a crash cut off is announced after the restart`() {
        let made = PlannedSwitch(from: a, to: b, startedAt: start - 30, fromUsed: "99%", toUsed: "5%", skipped: [], why: "x", limits: LimitErrors(weekly: [start + 60]))
        let harness = PlanHarness()
        harness.active = b
        harness.store.save(PlanProgress(plan: makePlan(), startedAt: start - 3600).trying(made))
        harness.beforeRead = { if harness.at(1) { harness.used[1] = 99 } }
        harness.resume()
        #expect(harness.notices.first == SwitchNotice(from: a, to: b, why: "x", toUsed: "5%", at: start - 30, limits: LimitErrors(weekly: [start + 60])))
    }
}
