import Foundation
import Testing
@testable import CswapCore

struct RecordedRulesTests {
    let rules = RecordedRules(root: temporaryDirectory().appendingPathComponent("data"))

    func run(_ arguments: String...) -> SwitchAtOutcome { rules.run(arguments, now: start) }

    var time: String { SwitchAt.timestamp(start) }

    // spectra-scenario: plan-rules / A rule with options / Read for the next proposal
    @Test func `A rule with options is stored in the user's words and shown back`() {
        #expect(run("--list").line == "no rules are recorded")
        let added = run("--add", "keep b for  Mondays", "--account", b, "--at", "90", "--after-reset", "end")
        #expect(added.exit == .switched)
        #expect(added.line == "recorded: 1. keep b for Mondays [stands for: --account b@example.com --at 90 --after-reset end, which Claude reads before it proposes a queue; recorded \(time)]")
        #expect(run("--add", "use all of it", "--rules", "use-everything-up").line.hasPrefix("recorded: 2. "))
        #expect(run("--list").line.split(separator: "\n").count == 2)
    }

    // spectra-scenario: plan-rules / A rule without an option / Only the words
    @Test func `A rule without options is its words`() {
        #expect(run("--add", "never switch during a meeting").line
            == "recorded: 1. never switch during a meeting [recorded \(time)]")
    }

    @Test func `Rules can be removed, and numbers are not used again`() {
        _ = run("--add", "one")
        _ = run("--add", "two")
        #expect(run("--remove", "2").line.hasPrefix("removed: 2. two "))
        #expect(run("--remove", "2").line == "there is no rule 2")
        #expect(run("--remove", "2").exit == .badArguments)
        #expect(run("--add", "three").line.hasPrefix("recorded: 3. three "))
        #expect(run("--list").line.contains("1. one "))
    }

    @Test(arguments: [
        [], ["--add"], ["--add", " "], ["--add", "--at"], ["--remove", "x"], ["--list", "all"], ["--start"],
        ["--add", "r", "--at"], ["--add", "r", "--at", "120"], ["--add", "r", "--rules", "mine"], ["--add", "r", "--after-reset", "later"],
        ["--add", "r", "--account", b], ["--add", "r", "--until", "2026-12-30T08:00:00+08:00"], ["--add", "r", "--at", "90", "--at", "91"],
    ])
    func `Wrong arguments store nothing`(arguments: [String]) {
        #expect(rules.run(arguments, now: start).exit == .badArguments)
        #expect(!FileManager.default.fileExists(atPath: rules.url.path))
    }

    @Test func `A damaged file is reported and kept`() throws {
        _ = run("--add", "one")
        try "not json".write(to: rules.url, atomically: true, encoding: .utf8)
        #expect(run("--list").exit == .agentFailed)
        #expect(run("--add", "two").exit == .agentFailed)
        #expect(try String(contentsOf: rules.url, encoding: .utf8) == "not json")
    }

    @Test func `Several processes at once lose no rule`() {
        DispatchQueue.concurrentPerform(iterations: 8) { _ = run("--add", "rule \($0)") }
        #expect(run("--list").line.split(separator: "\n").count == 8)
    }

    /// A stored rule must never be taken as agreement to a queue.
    // spectra-scenario: plan-rules / There is a queue / Only the command itself reads them
    @Test func `Nothing that sets a queue or switches reads the recorded rules`() throws {
        let sources = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let users = try FileManager.default.subpathsOfDirectory(atPath: sources.path).filter { $0.hasSuffix(".swift") }.filter {
            try String(contentsOf: sources.appendingPathComponent($0), encoding: .utf8).contains(/RecordedRule|plan-rules\.json/)
        }
        #expect(Set(users) == ["CswapCore/RecordedRules.swift", "cswap-connector/main.swift"])
    }
}
