import Foundation
import Testing
@testable import CswapCore

struct SessionContextTests {
    let block = AccountsBlock(timeZone: taipei)

    func accounts() throws -> [Account] {
        let (r, _) = reader(list: .result(0, Fixture.text("list_ok.json")))
        return try r.accounts().get()
    }

    // spec-example: session-usage-context / one line per account
    @Test func `Ultra account line matches the spec example`() throws {
        let line = block.line(for: try accounts()[2])
        #expect(line == "* 3 c@example.com (active) · Ultra · 7d 85% (resets 11-25 11:00) · Fable 100% (resets 11-25 11:00)")
    }

    // spec-example: session-usage-context / with and without a 5-hour window
    @Test func `No five-hour entry when cswap reports none`() throws {
        #expect(!block.line(for: try accounts()[2]).contains("5h"))
        // Account 1 has one, with a microsecond fraction in its reset time.
        #expect(block.line(for: try accounts()[0]) == "- 1 a@example.com · Max 5x · 5h 42.5% (resets 11-23 16:00) · 7d 10% (resets 11-28 08:00)")
    }

    // spec-example: session-usage-context / stale and missing readings
    @Test func `Stale reading is labelled with its age`() throws {
        let line = block.line(for: try accounts()[1])
        #expect(line.hasSuffix("(as of 12 min ago)"))
        #expect(line == "- 2 b@example.com · Ultra · 7d 9% (resets 11-30 14:00) (as of 12 min ago)")
    }

    // spec-example: session-usage-context / stale and missing readings
    @Test func `Unavailable without a last good reading`() throws {
        let json = #"{"schemaVersion":1,"accounts":[{"number":5,"email":"e@example.com","usageStatus":"unavailable","usageError":"http-429"},{"number":6,"email":"f@example.com","usageStatus":"token_expired"}]}"#
        let (r, _) = reader(list: .result(0, json))
        let lines = try r.accounts().get().map(block.line(for:))
        #expect(lines == ["- 5 e@example.com · usage unavailable (http-429)", "- 6 f@example.com · usage unavailable (unknown)"])
    }

    @Test func `Null percentage shows n/a`() {
        #expect(block.entry("7d", UsageWindow(pct: nil, resetsAt: nil)) == "7d n/a")
    }

    @Test func `Block starts with the header and has one line per account`() throws {
        let (r, _) = reader(list: .result(0, Fixture.text("list_ok.json")))
        let output = SessionContext.output(reader: r, block: block)
        let context = try additionalContext(output)
        let lines = context.split(separator: "\n")
        #expect(lines.first == "cswap accounts")
        #expect(lines.count == 4)
    }

    // spec-example: session-usage-context / cswap not on PATH
    @Test func `Fails open when cswap is missing`() throws {
        let (r, _) = reader()
        let context = try additionalContext(SessionContext.output(reader: r, block: block))
        #expect(context == "cswap-connector: cswap not found; install claude-swap to see account usage")
    }

    // spec-example: session-usage-context / cswap not on PATH
    @Test func `The built hook fails open without cswap on PATH`() throws {
        let process = Process()
        process.executableURL = MCPTests.binary
        process.arguments = ["session-context"]
        // A home and a data folder of its own: this hook hands over reports once and starts `usage-update`.
        let home = temporaryDirectory()
        process.environment = ["PATH": home.path, "HOME": home.path, "CLAUDE_PLUGIN_DATA": home.appendingPathComponent("data").path]
        let output = Pipe()
        process.standardOutput = output
        process.standardInput = FileHandle.nullDevice
        try process.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
        let context = try additionalContext(String(decoding: data, as: UTF8.self))
        #expect(context == "cswap-connector: cswap not found; install claude-swap to see account usage")
    }

    // MARK: - How a registered switch or queue ended

    static let label = "com.example.report-test"

    func reports() -> EndReports { EndReports(root: temporaryDirectory(), label: Self.label) }

    // spectra-scenario: session-usage-context / Two sessions start / Only the first one
    @Test func `A report is shown at one session start, after the accounts`() throws {
        let reports = reports()
        reports.write("cswap switch report: the queue ended")
        let (r, _) = reader(list: .result(0, Fixture.text("list_ok.json")))
        let first = try additionalContext(SessionContext.output(reader: r, block: block, reports: reports))
        #expect(first.hasPrefix("cswap accounts\n"))
        #expect(first.hasSuffix("\n\ncswap switch report: the queue ended\n\n" + EndReports.instruction))
        let second = try additionalContext(SessionContext.output(reader: r, block: block, reports: reports))
        #expect(second == block.render(try accounts()))
        #expect(try FileManager.default.contentsOfDirectory(atPath: reports.root.path).isEmpty)
    }

    @Test func `A report is shown even when cswap cannot be read`() throws {
        let reports = reports()
        reports.write("the end")
        let (r, _) = reader()
        #expect(try additionalContext(SessionContext.output(reader: r, reports: reports)).contains("\n\nthe end\n\n"))
    }

    @Test func `Of several sessions that start at once, one gets the report`() {
        let reports = reports()
        reports.write("the end")
        let taken = NSLock(), done = DispatchGroup()
        nonisolated(unsafe) var all: [String] = []
        for _ in 0..<8 {
            done.enter()
            Thread.detachNewThread {
                let mine = reports.take()
                taken.withLock { all += mine }
                done.leave()
            }
        }
        done.wait()
        #expect(all == ["the end"])
    }

    // spectra-scenario: switch-at / Cancelled after it ended by itself / One report for one run
    @Test func `A new run keeps an unseen report, and the first report of a run stays`() {
        let reports = reports()
        reports.write("first run")
        reports.write("first run, started again after its end")
        reports.setAside()
        #expect(!reports.hasCurrent)
        reports.write("second run")
        #expect(Set(reports.take()) == ["first run", "second run"])
        #expect(EndReports(root: reports.root, label: "com.example.other").take().isEmpty)
    }

    private func additionalContext(_ output: String) throws -> String {
        let object = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
        let specific = try #require(object["hookSpecificOutput"] as? [String: Any])
        #expect(specific["hookEventName"] as? String == "SessionStart")
        return try #require(specific["additionalContext"] as? String)
    }
}
