import Foundation
import Testing
@testable import CswapCore

/// Replacing a running plan is one step. If it fails, the running one goes on.
extension SwitchAgentTests {
    /// The plan a, b, c now on c, with a used.
    func onC() throws -> PlanProgress {
        _ = try registerPlan().get()
        let made = PlannedSwitch(from: a, to: c, startedAt: start, fromUsed: "99%", toUsed: "5%", skipped: [])
        let progress = agent.progress.load()!.trying(made).confirming(c, at: start)
        agent.progress.save(progress)
        agent.question.write("a question")
        log("the old log\n")
        return progress
    }

    func replace(_ steps: [String]) -> Result<String, SwitchAgentError> {
        let plan = SwitchPlan(steps: steps.map { .init(email: $0, leave: .standard) }, until: planEnd, interval: 60)
        return agent.register(plan, replace: true, binary: "/data/bin/cswap-connector", cswap: "/opt/tools/cswap", environment: [:])
    }

    /// The old plan is registered, runs, and has its progress and its question.
    func expectUnchanged(_ old: PlanProgress, running: Bool = true) throws {
        #expect(agent.progress.load() == old)
        #expect(try plist()["ProgramArguments"] as? [String] == ["/data/bin/cswap-connector", "switch-at"] + old.plan.registeredArguments)
        #expect(launchctl.loaded == running)
        #expect(agent.reports.take().isEmpty)
        #expect(agent.question.take()?.hasPrefix("a question") == true)
    }

    @Test func `A new plan takes the place of the running one in one step`() throws {
        let old = try onC()
        launchctl.onStart = {}
        #expect(try replace([c, b]).get().hasPrefix("registered: a plan of 2 accounts (c@example.com, b@example.com)"))
        #expect(launchctl.changes.map(\.first) == ["bootstrap", "bootout", "bootstrap"])
        let progress = try #require(agent.progress.load())
        #expect(progress.current == c)
        #expect(progress.usedBefore == [a])
        #expect(progress.plan != old.plan)
        #expect(agent.question.take() == nil)
        #expect(try String(contentsOf: agent.logURL, encoding: .utf8).hasPrefix("the old log\n"))
        let reports = agent.reports.take()
        #expect(reports.count == 1)
        #expect(reports.first?.contains("ended at \(SwitchAt.timestamp(start)): a new plan took its place") == true)
        #expect(reports.first?.contains("a@example.com (99%) -> c@example.com (5%)") == true)
    }

    @Test func `A limit error the running plan has seen counts for the plan that takes its place`() throws {
        let errors = LimitErrors(weekly: [start + 86400])
        agent.progress.save(try onC().finding(errors, now: start))
        launchctl.onStart = {}
        _ = try replace([c, b]).get()
        #expect(agent.progress.load()?.limitErrors == errors)
    }

    @Test func `An account the running plan has used cannot come back, also after two replacements`() throws {
        let old = try onC()
        #expect(message(replace([c, b, a])) == "a@example.com was already used by the running plan, and a plan uses each account once; the running plan goes on unchanged")
        try expectUnchanged(old)
        launchctl.onStart = {}
        _ = try replace([c, b]).get()
        #expect(message(replace([c, a]))?.hasPrefix("a@example.com was already used") == true)
    }

    @Test func `A new plan that launchd refuses leaves the running one as it was`() throws {
        let old = try onC()
        // The second bootstrap restores the old plan.
        launchctl.bootstrapFailures = 1
        #expect(message(replace([c, b]))?.hasSuffix("; the running plan goes on unchanged") == true)
        try expectUnchanged(old)
    }

    @Test func `If the running plan cannot be started again, that is said`() throws {
        let old = try onC()
        launchctl.bootstrapExit = 5
        #expect(message(replace([c, b]))?.hasSuffix("it starts at the next login") == true)
        try expectUnchanged(old, running: false)
    }

    @Test func `A new plan must start on the account in use`() throws {
        let old = try onC()
        #expect(message(replace([b, c])) == "the running plan is now on c@example.com, not on b@example.com; the running plan goes on unchanged")
        try expectUnchanged(old)
    }

    @Test func `A plan is not replaced in the middle of a switch`() throws {
        let old = try onC().trying(PlannedSwitch(from: c, to: b, startedAt: start, fromUsed: "99%", toUsed: "5%", skipped: []))
        agent.progress.save(old)
        #expect(message(replace([c, b])) == "the running plan was just switching to b@example.com; the running plan goes on unchanged")
        try expectUnchanged(old)
    }

    @Test func `Nothing is replaced when the running plan does not stop`() throws {
        let old = try onC()
        launchctl.bootoutWorks = false
        #expect(message(replace([c, b]))?.contains("nothing was replaced") == true)
        try expectUnchanged(old)
    }

    @Test func `Only a running plan can be replaced`() throws {
        #expect(message(replace([a, b])) == SwitchAgent.nothingToReplace.line)
        _ = register()
        #expect(message(replace([a, b])) == SwitchAgent.nothingToReplace.line)
        _ = agent.cancel()
        _ = registerPlan()
        agent.progress.save(agent.progress.load()!.ending(.lastAccount, at: start))
        #expect(message(replace([a, b])) == SwitchAgent.nothingToReplace.line)
    }

    @Test func `A plan that ends removes its question`() throws {
        _ = try onC()
        agent.finish()
        #expect(agent.question.take() == nil)
        _ = try onC()
        _ = agent.cancel()
        #expect(agent.question.take() == nil)
    }
}
