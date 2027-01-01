import Foundation
import Testing
@testable import CswapCore

struct SwitchAtOptionsTests {
    static let valid = ["--from", from, "--to", to, "--at", "99"]

    func message(_ arguments: [String]) -> String? {
        guard case .failure(let error) = SwitchAtCommand.parse(arguments, now: start) else { return nil }
        return error.message
    }

    func watch(_ arguments: [String]) throws -> SwitchAtOptions {
        guard case .watch(let options) = try SwitchAtCommand.parse(arguments, now: start).get() else {
            throw SwitchAtArgumentError(message: "not a watch command")
        }
        return options
    }

    @Test func `Defaults`() throws {
        let options = try watch(Self.valid)
        #expect(options == SwitchAtOptions(from: from, to: to, at: 99, until: nil, interval: nil, dryRun: false))
    }

    @Test func `Every option`() throws {
        let options = try watch(Self.valid + ["--until", weeklyReset, "--interval", "30", "--dry-run"])
        #expect(options.until == start + 6 * 3600)
        #expect(options.interval == 30)
        #expect(options.dryRun)
    }

    @Test(arguments: ["40", "85.5", "99.9", "100", "100.0"])
    func `Thresholds in range`(at: String) throws {
        #expect(try watch(["--from", from, "--to", to, "--at", at]).at == Double(at))
    }

    @Test(arguments: ["39.9", "99.95", "100.1", "-5", "nan", "inf", "99%", ""])
    func `Thresholds out of range`(at: String) {
        #expect(message(["--from", from, "--to", to, "--at", at]) == "--at must be a number from 40 to 99.9, or 100")
    }

    @Test(arguments: ["0", "3601", "nan", "x"])
    func `Bad intervals`(interval: String) {
        #expect(message(Self.valid + ["--interval", interval]) == "--interval must be a number of seconds from 1 to 3600")
    }

    @Test(arguments: ["2026-12-28T14:00:00", "2026-12-28", "14:00", "tomorrow"])
    func `Until needs a full time with an offset`(until: String) {
        #expect(message(Self.valid + ["--until", until])
            == "--until must be an ISO 8601 time with an offset, such as 2026-01-31T14:00:00+08:00")
    }

    @Test func `Until in the past`() {
        #expect(message(Self.valid + ["--until", "2026-12-28T07:59:59+08:00"]) == "--until is in the past")
    }

    @Test func `Until in UTC`() throws {
        let options = try watch(Self.valid + ["--until", "2026-12-28T06:00:00Z"])
        #expect(options.until == start + 6 * 3600)
    }

    // spectra-scenario: switch-at / Invalid arguments / rejected arguments
    @Test(arguments: [
        (["--to", to, "--at", "99"], "--from is required"),
        (["--from", from, "--at", "99"], "--to is required"),
        (["--from", from, "--to", to], "--at is required"),
        (["--from", from, "--to", from, "--at", "99"], "--from and --to are the same account"),
        (["--from", "--to", to, "--at", "99"], "--from needs a value"),
        (["--from", from, "--to", to, "--at"], "--at needs a value"),
        (["--from", from, "--to", to, "--to", third, "--at", "99"], "--to is given twice"),
        (["--from", from, "--to", to, "--at", "99", "--strategy", "best"], "unknown argument --strategy"),
        ([], "--from is required"),
    ])
    func `Wrong command lines`(arguments: [String], expected: String) {
        #expect(message(arguments) == expected)
    }

    // MARK: - Commands

    @Test func `Command forms`() throws {
        let options = SwitchAtOptions(from: from, to: to, at: 99, until: nil, interval: nil, dryRun: false)
        #expect(try SwitchAtCommand.parse(Self.valid + ["--background"], now: start).get() == .register(options))
        #expect(try SwitchAtCommand.parse(["--status"], now: start).get() == .status)
        #expect(try SwitchAtCommand.parse(["--cancel"], now: start).get() == .cancel)
        #expect(try SwitchAtCommand.parse(["--help"], now: start).get() == .help)
    }

    // spectra-scenario: switch-at / Invalid arguments / An option given twice
    @Test func `An option without a value is given once`() {
        #expect(message(Self.valid + ["--dry-run", "--dry-run"]) == "--dry-run is given twice")
    }

    @Test func `Forms that do not combine`() {
        #expect(message(["--status", "--cancel"]) == "--status takes no other arguments")
        #expect(message(["--cancel", "--from", from]) == "--cancel takes no other arguments")
        #expect(message(Self.valid + ["--status"]) == "--status takes no other arguments")
        #expect(message(Self.valid + ["--background", "--dry-run"]) == "--background and --dry-run cannot be combined")
    }

    /// A plan of 0.7.0 is a queue that goes round once.
    // spectra-scenario: switch-at / A plan / Two accounts of a plan
    @Test func `The options of a plan name the queue command for the same accounts`() {
        let accounts = ["--account", from, "--account", to]
        #expect(message(accounts + ["--dry-run"])?.contains("`queue set a@example.com b@example.com --once`") == true)
        #expect(message(["--account", "a b", "--account", "$(x)", "--replace"])?.contains("`queue set 'a b' '$(x)' --once`") == true)
        for option in [["--rules", "use-everything-up"], ["--after-reset", "keep"], ["--replace"]] {
            #expect(message(accounts + option)?.contains("queue set") == true, "\(option)")
        }
        #expect(message(["--from", from, "--to", to, "--at", "2026-12-29T08:00:00+08:00"])?.contains("queue switch") == true)
    }
}
