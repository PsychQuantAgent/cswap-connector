import Foundation
import Testing
@testable import CswapCore

struct SwitchPlanOptionsTests {
    func parse(_ arguments: String) -> Result<SwitchAtCommand, SwitchAtArgumentError> {
        SwitchAtCommand.parse(arguments.split(separator: " ").map(String.init), now: start)
    }

    func message(_ arguments: String) -> String? {
        if case .failure(let error) = parse(arguments) { return error.message }
        return nil
    }

    static let until = "--until 2026-12-30T08:00:00+08:00"

    @Test func `Accounts keep their order, and no condition differs from 99 percent`() throws {
        let command = try parse("--account \(a) --account \(b) --at 95 --account \(c) --at 2026-12-29T09:30:00+09:00 \(Self.until) --background").get()
        #expect(command == .registerPlan(SwitchPlan(steps: [
            .init(email: a, leave: .standard), .init(email: b, leave: .usage(95)), .init(email: c, leave: .time(start + 24.5 * 3600)),
        ], until: planEnd, interval: 60)))
    }

    @Test func `A dry run may leave the deadline to the default`() throws {
        #expect(try parse("--account \(a) --account \(b) --at 99 --interval 30 --dry-run").get()
            == .previewPlan(steps: [.init(email: a, leave: .standard), .init(email: b, leave: .usage(99))], until: nil, interval: 30))
    }

    @Test func `What launchd runs parses back to the same plan`() throws {
        let plan = makePlan([.usage(100), .time(start + 3600), .usage(99)])
        #expect(try SwitchAtCommand.parse(plan.registeredArguments, now: start).get() == .resumePlan(plan))
        // Also after its times have passed.
        #expect(try SwitchAtCommand.parse(plan.registeredArguments, now: planEnd + 1).get() == .resumePlan(plan))
    }

    @Test func `Named rules hold for the accounts without a condition of their own`() throws {
        let command = try parse("--rules use-everything-up --account \(a) --account \(b) --at 95 --account \(c) --after-reset end \(Self.until) --replace --background").get()
        let plan = SwitchPlan(steps: [
            .init(email: a, leave: .useUp), .init(email: b, leave: .usage(95)), .init(email: c, leave: .useUp, afterReset: .end),
        ], until: planEnd, interval: 60)
        #expect(command == .registerPlan(plan, replace: true))
        #expect(plan.rules == .everything)
        #expect(try SwitchAtCommand.parse(plan.registeredArguments, now: start).get() == .resumePlan(plan))
        #expect(try parse("--rules use-what-expires-first --account \(a) --account \(b) --after-reset keep --replace --dry-run").get()
            == .previewPlan(steps: [.init(email: a, leave: .standard), .init(email: b, leave: .standard, afterReset: .keep)], until: nil, interval: 60, replace: true))
    }

    @Test(arguments: [
        ("--rules mine --account \(a) --account \(b) \(until) --background", "--rules must be use-what-expires-first or use-everything-up"),
        ("--after-reset end --account \(a) --account \(b) \(until) --background", "--after-reset must follow the --account it belongs to"),
        ("--account \(a) --account \(b) --after-reset later \(until) --background", "--after-reset must be keep or end"),
        ("--account \(a) --account \(b) --after-reset end --after-reset keep \(until) --background", "--after-reset is given twice for b@example.com"),
        ("--from \(a) --to \(b) --at 99 --replace --background", "--replace is only for a plan"),
        ("--from \(a) --to \(b) --at 99 --rules use-everything-up", "--rules is only for a plan"),
        ("--account \(a) \(until) --background", "a plan needs two or more --account"),
        ("--account \(a) --account \(a) \(until) --background", "--account a@example.com is given twice"),
        ("--at 99 --account \(a) --account \(b) \(until) --background", "in a plan, --at must follow the --account it belongs to"),
        ("--account \(a) --at 99 --at 98 --account \(b) \(until) --background", "--at is given twice for a@example.com"),
        ("--account \(a) --from \(a) --account \(b) \(until) --background", "--account cannot be combined with --from or --to"),
        ("--from \(a) --to \(b) --at 99 --account \(b)", "--account cannot be combined with --from or --to"),
        ("--account \(a) --account \(b) \(until)", "a plan needs --background or --dry-run"),
        ("--account \(a) --account \(b) --background", "a plan needs --until with --background; --dry-run shows the default"),
        ("--account \(a) --account \(b) --at 2026-12-29T09:30:00 \(until) --background",
         "--at must be a number from 40 to 99.9, or 100, or in a plan an ISO 8601 time with an offset, such as 2026-01-31T14:00:00+08:00"),
        ("--account \(a) --account \(b) --at 99.95 \(until) --background",
         "--at must be a number from 40 to 99.9, or 100, or in a plan an ISO 8601 time with an offset, such as 2026-01-31T14:00:00+08:00"),
        ("--account \(a) --at 2026-12-28T07:00:00+08:00 --account \(b) \(until) --background", "the leave time of a@example.com is in the past"),
        ("--account \(a) --at 2026-12-30T08:00:00+08:00 --account \(b) \(until) --background", "the leave time of a@example.com is not before --until"),
        ("--account \(a) --account \(b) --until 2026-12-28T07:00:00+08:00 --background", "--until is in the past"),
        ("--account \(a) --account \(b) --dry-run --background", "--background and --dry-run cannot be combined"),
        ("--account --account \(b)", "--account needs a value"),
    ])
    func `Wrong plans`(arguments: String, expected: String) {
        #expect(message(arguments) == expected)
    }

    @Test func `One switch still takes only a percentage`() {
        #expect(message("--from \(a) --to \(b) --at 2026-12-29T09:30:00+08:00") == "--at must be a number from 40 to 99.9, or 100")
    }
}
