import Foundation
import Testing
@testable import CswapCore

/// The queue as a line of accounts: in use, waiting, resting.
struct QueueDrawingTests {
    let h = QueueHarness(), hour: TimeInterval = 3600, day: TimeInterval = 86400

    @discardableResult
    func run(_ line: String) -> SwitchAtOutcome {
        h.subject.run(line.split(separator: " ").map { ["a": a, "b": b, "c": c][String($0)] ?? String($0) })
    }

    func at(_ date: Date) -> String { QueueText.time(date, now: h.clock) }
    /// The lines of the drawing, without what stands above and below it.
    func drawing() -> [String] { h.queue.map { QueueDrawing.lines($0, h.clock) } ?? [] }
    /// The line of an account, and those below it up to the next account.
    func block(_ name: String) -> String {
        let lines = drawing(), first = lines.firstIndex { $0.contains(name) } ?? lines.endIndex
        let next = lines[first...].dropFirst().firstIndex { $0.contains("@") || $0.hasPrefix("---") } ?? lines.endIndex
        return lines[first..<next].joined(separator: "\n")
    }

    /// What stands beside the name of an account, also when it does not fit into one line.
    func beside(_ name: String) -> String { block(name).components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ") }

    // MARK: - Three parts

    // spectra-scenario: account-queue / Accounts that wait and rest / Three parts
    @Test func `The accounts are in use, waiting or resting`() {
        h.used[b] = 100
        h.set()
        #expect(drawing() == [
            "In use      > 1 a@example.com   ██████████░░░░░░░░░┊  50%, until 98%",
            "              |                 resets \(at(resetOf[a]!))",
            "              v",
            "Next (3rd)    3 c@example.com   ████░░░░░░░░░░░░░░░┊  20%, until 98%",
            "                                resets \(at(resetOf[c]!))",
            "",
            "--- Resting, back in the queue after their reset ---",
            "              2 b@example.com   100%  full, back \(at(resetOf[b]!)) at the end",
        ])
    }

    // spectra-scenario: account-queue / Accounts that wait and rest / Unknown usage
    @Test func `An account with unknown usage waits`() {
        h.used[b] = .some(nil)
        h.set()
        #expect(block(b).hasPrefix("2nd           2 \(b)   usage unknown\n") && block(c).hasPrefix("Next (3rd)    3 \(c)   ████"), "\(drawing())")
        #expect(!drawing().contains { $0.hasPrefix("---") } && h.queue?.next(h.clock)?.id == AccountID(c))
    }

    @Test func `Nobody waits`() {
        (h.used[b], h.used[c]) = (100, 100)
        h.set()
        let lines = drawing()
        #expect(!lines.contains { $0.contains(" v") || $0.contains(" |") || $0.contains("Next") } && lines.count == 6, "\(lines)")
    }

    @Test func `The account in use is not in the queue`() {
        h.set([a, b])
        h.active = c
        h.pass(minutes: 11)
        let text = run("show").line
        #expect(text.contains("In use > 3 \(c)   not in the queue\n") || text.contains("> 3 \(c)   not in the queue\n"), "\(text)")
        #expect(text.contains("1 \(a)   ") && text.contains("2 \(b)   ") && text.contains("Next (1st)"))
    }

    @Test func `An ended queue has nobody next and nobody resting`() {
        h.used[b] = 100
        run("set a b c --once")
        h.active = c
        h.pass(minutes: 11)
        let text = run("show").line
        #expect(h.queue?.state == .ended && !text.contains("Next (") && !text.contains("---") && !text.contains(", back "), "\(text)")
    }

    // MARK: - The bar

    // spectra-scenario: account-queue / The bar / 38 percent of 85
    @Test func `The bar has the mark where the account is left`() {
        #expect(QueueDrawing.bar(used: 38, until: 85) == "████████░░░░░░░░░┊··")
    }

    // spectra-scenario: account-queue / The bar / Past the mark, and without one
    @Test func `The bar past the mark, at its end, and without one`() {
        #expect(QueueDrawing.bar(used: 96, until: 85) == "█████████████████┊█·")
        #expect(QueueDrawing.bar(used: 1, until: 98) == "░░░░░░░░░░░░░░░░░░░┊")
        #expect(QueueDrawing.bar(used: 40, until: 100) == "████████░░░░░░░░░░░░")
        for used in stride(from: 0.0, through: 100, by: 0.5) { for until in stride(from: 10.0, through: 100, by: 0.5) { #expect(QueueDrawing.bar(used: used, until: until).count == 20) } }
    }

    // MARK: - What changes later

    // spectra-scenario: account-queue / What changes later / Two steps and the reset
    @Test func `The steps of a limit stand below its account`() {
        h.set()
        run("limit a 85 --last-day 95")
        let text = block(a), reset = resetOf[a]!
        #expect(text.contains("50%, until 85%\n"))
        // The three do not fit into one line.
        let below = text.split(separator: "\n").dropFirst().map { $0.drop { " |".contains($0) } }.filter { $0 != "v" }.joined(separator: " ")
        #expect(below == "95% from \(at(reset - day)), used up from \(at(reset - hour)), resets \(at(reset))", "\(text)")
    }

    // spectra-scenario: account-queue / What changes later / Nothing is known
    @Test func `Without anything known there is no text below`() {
        h.used[b] = .some(nil)
        h.resets[b] = .some(nil)
        h.set()
        #expect(block(b).components(separatedBy: "\n").dropFirst().allSatisfy { ["|", "v"].contains($0.trimmingCharacters(in: .whitespaces)) }, "\(block(b))")
    }

    // spectra-scenario: account-limits / A queue with limits / Only this week, then another one
    @Test func `A limit for this week says what comes after it`() {
        h.set()
        run("limit b 85")
        run("limit b 100 --this-week")
        #expect(block(b).contains("40%, may be used up") && block(b).contains("limit only this week, then 85%"))
        run("skip b")
        #expect(beside(b).hasSuffix("40%  skipped, back \(at(resetOf[b]!)) at the end, until 85%"), "\(block(b))")
    }

    @Test func `A 5-hour window that is almost used up is named`() {
        (h.five[a], h.five[b]) = ((96, start + 3 * hour), (94, start + 3 * hour))
        h.set()
        #expect(block(a).contains("5 hours 96% until \(QueueText.format(start + 3 * hour, "HH:mm"))") && !block(b).contains("5 hours"))
    }

    @Test func `In the last hour of its week an account may be used up`() {
        h.set()
        h.clock = resetOf[a]! - hour / 2
        #expect(block(a).contains("50%, may be used up"))
        run("limit a 85 --last-hour 90")
        h.clock = resetOf[a]! - hour / 2
        #expect(block(a).contains("50%, until 90%"))
    }

    // MARK: - Coming back

    // spectra-scenario: account-queue / An account comes back / The end of 5 hours
    @Test func `An account at its 5-hour limit comes back at its place`() {
        h.five[b] = (100, start + 3 * hour)
        h.set()
        #expect(beside(b).hasSuffix("40%  5-hour limit, back \(at(start + 3 * hour)) as 2nd"), "\(block(b))")
        #expect(drawing().contains("--- Resting, back in the queue after their reset ---"))
    }

    // spectra-scenario: account-queue / An account comes back / A limit that rises
    @Test func `An account comes back when its limit rises, if enough is left then`() {
        h.used[b] = 85
        h.set()
        run("limit b 85 --last-day 95")
        #expect(beside(b).hasSuffix("85%  at its limit of 85%, back \(at(resetOf[b]! - day)) as 2nd, until 95%"), "\(block(b))")
        #expect(drawing().contains("--- Resting ---"))
        h.used[b] = 88
        h.pass(minutes: 11)
        run("show")
        #expect(beside(b).hasSuffix("88%  at its limit of 85%, back \(at(resetOf[b]!)) at the end, until 85%"), "\(block(b))")
    }

    // spectra-scenario: account-queue / An account comes back / What is said and what happens
    @Test func `An account is offered at the time that is said`() {
        var random = SeededGenerator(state: 41), inPlace = 0
        for _ in 0..<4000 {
            var queue = Queue([a, b], inUse: a, now: start), entry = queue.accounts[1]
            entry.used7d = [Double.random(in: 0...100, using: &random), 85, 90, 99].randomElement(using: &random)
            entry.resetsAt = start + Double.random(in: 0.5...160, using: &random) * hour
            if Bool.random(using: &random) { (entry.used5h, entry.resets5hAt) = ([50, 98, 100].randomElement(using: &random), start + Double.random(in: 0.1...5, using: &random) * hour) }
            queue.accounts[1] = entry
            let steps = (0..<3).map { _ in [40, 60, 85, 90, 95, 100.0].randomElement(using: &random)! }.sorted()
            var limit = AccountLimits.Entry(account: entry.id)
            limit.always = Bool.random(using: &random) ? AccountLimit(steps[0], lastDay: steps[1], lastHour: steps[2]) : nil
            limit.isSkipped = Int.random(in: 0..<5, using: &random) == 0
            limit.until = entry.resetsAt
            queue.limits = [limit]
            guard queue.obstacle(of: entry, start) != nil, let back = queue.back(entry, start) else { continue }
            guard back.isAtItsPlace else {
                #expect(back.at == entry.resetsAt)
                for minutes in stride(from: 0.0, to: back.at.timeIntervalSince(start) / 60, by: 7) { #expect(queue.obstacle(of: entry, start + minutes * 60) != nil, "\(entry) \(limit)") }
                continue
            }
            inPlace += 1
            #expect(queue.obstacle(of: entry, back.at) == nil && queue.obstacle(of: entry, back.at - 60) != nil, "\(entry) \(limit)")
        }
        #expect(inPlace > 100)
    }

    // spectra-scenario: account-queue / An account comes back / No longer in cswap
    @Test func `An account that cswap has lost comes back at no time`() {
        h.set()
        h.missing = [b]
        h.pass(minutes: 11)
        run("show")
        #expect(beside(b).hasSuffix("not in cswap any more") && drawing().contains("--- Resting ---"), "\(drawing())")
    }

    // MARK: - Names

    // spectra-scenario: account-queue / Long names / Two of three are shortened
    @Test func `Long names are shortened where that is clear`() {
        let long = ["quite.long.name.number.one@mail.example.com", "quite.long.name.number.two@mail.example.com", "quite.long.name.number.one@post.example.com"]
        let keys = (h.keys, h.active, h.used, h.resets)
        defer { (h.keys, h.active, h.used, h.resets) = keys }
        (h.keys, h.active) = (long, long[0])
        for (index, name) in long.enumerated() { (h.used[name], h.resets[name]) = (10, start + Double(index + 4) * day) }
        h.set()
        let lines = drawing()
        #expect(lines.contains { $0.contains("1 \(long[0])   ") } && lines.contains { $0.contains("3 \(long[2])   ") }, "\(lines)")
        #expect(lines.contains { $0.contains("2 quite.long.name.number.two   ") }, "\(lines)")
        h.set([long[1], long[0]])
        #expect(!drawing().isEmpty)
    }

    @Test func `A drawing with addresses of usual length fits into 80 characters`() {
        let names = ["some.account.name1@gmail.example.com", "account2@example.com", "statistics.learning@gmail.example.com"]
        (h.keys, h.active) = (names, names[0])
        for (index, name) in names.enumerated() { (h.used[name], h.resets[name]) = (100 - Double(index) * 40, start + Double(index + 4) * day) }
        h.set()
        h.subject.run(["limit", names[2], "85", "--last-day", "95", "--this-week"])
        let lines = drawing()
        #expect(lines.allSatisfy { $0.count <= 80 } && lines.contains { $0.contains("3 statistics.learning   ") }, "\(lines.joined(separator: "\n"))")
    }

    /// The times are made from local ones, so the texts are the same in every time zone.
    @Test func `The drawings in the README and in the skill are those of the program`() throws {
        func local(_ dayOfMonth: Int, _ hours: Int) -> Date { Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: dayOfMonth, hour: hours))! }
        func made(_ queue: [String]) -> String {
            var made = Queue(queue, inUse: a, now: local(1, 9))
            let used = [a: 38.0, b: 1, c: 100], resets = [a: local(3, 1), b: local(3, 16), c: local(4, 17)]
            made.listed = accounts(queueList(active: a, [:], resets: ["d@example.com": start], keys: [a, b, c, "d@example.com"])).map(ListedAccount.init)
            for index in made.accounts.indices { (made.accounts[index].used7d, made.accounts[index].resetsAt) = (used[queue[index]], resets[queue[index]]) }
            made.limits = [.init(account: AccountID(a), always: AccountLimit(85, lastDay: 95)), .init(account: AccountID(b), always: AccountLimit(90))]
            return QueueDrawing.lines(made, local(1, 9)).joined(separator: "\n")
        }
        let root = WrapperTests.plugin.deletingLastPathComponent().deletingLastPathComponent()
        let readme = try String(contentsOf: root.appendingPathComponent("README.md"), encoding: .utf8)
        let skill = try String(contentsOf: WrapperTests.plugin.appendingPathComponent("skills/cswap-switch/SKILL.md"), encoding: .utf8)
        let (long, short) = (made([a, b, "d@example.com", c]), made([a, b, c]))
        #expect(readme.contains("```\n\(long)\n```"), "\(long)")
        #expect(skill.contains("```\n\(short)\n```"), "\(short)")
    }

    @Test func `Before and After are two drawings`() {
        h.set()
        let halves = run("move c 2").line.components(separatedBy: "\n\nAfter:\n")
        #expect(halves.count == 2 && halves.allSatisfy { $0.contains("\n\nIn use  > 1 \(a)   ") && $0.contains("\n\nRules: ") == false || $0.contains("Rules: ") }, "\(halves)")
        #expect(halves[0].contains("Next      2 \(b)") && halves[0].contains("3rd       3 \(c)") && halves[1].contains("Next      3 \(c)") && halves[1].contains("3rd       2 \(b)"))
    }
}
