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
        #expect(text.contains("In use      > 3 \(c)   not in the queue\n"), "\(text)")
        #expect(text.contains("1 \(a)   ") && text.contains("2 \(b)   ") && text.contains("Next (1st)"))
    }

    @Test func `An ended queue has nobody next and nobody resting`() {
        h.used[b] = 100
        run("set a b c --once")
        h.active = c
        h.pass(minutes: 11)
        let text = run("show").line
        #expect(h.queue?.state == .ended && !text.contains("Next (") && !text.contains("---") && !text.contains(", back "), "\(text)")
        #expect(!text.contains("until") && !text.contains("         v\n") && text.contains("██████████░░░░░░░░░░  50%\n"), "\(text)")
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
        #expect(beside(b).hasSuffix("40%  5-hour limit, back \(at(start + 3 * hour)) at its place, resets \(at(resetOf[b]!))") && block(b).hasPrefix("2nd "), "\(block(b))")
        #expect(drawing().contains("--- Resting, back in the queue after their reset ---"))
    }

    // spectra-scenario: account-queue / An account comes back / A limit that rises
    @Test func `An account comes back when its limit rises, if enough is left then`() {
        h.used[b] = 85
        h.set()
        run("limit b 85 --last-day 95")
        #expect(beside(b).hasSuffix("85%  at its limit of 85%, back \(at(resetOf[b]! - day)) at its place, until 95%, resets \(at(resetOf[b]!))") && block(b).hasPrefix("2nd "), "\(block(b))")
        #expect(drawing().contains("--- Resting ---"))
        // By then the week of a is over, so b has moved up: no number may be said for that time.
        #expect(!drawing().contains { $0.contains("as 2nd") })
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
            if back.isAtTheEnd {
                // As the next look finds it, with a new week and the same 5 hours.
                var later = entry
                (later.used7d, later.resetsAt) = (0, entry.resetsAt! + 7 * day)
                #expect(back.at >= entry.resetsAt! && queue.obstacle(of: later, back.at) == nil, "\(entry) \(limit)")
                #expect(back.at == entry.resetsAt || queue.obstacle(of: later, back.at - 60) != nil, "\(entry) \(limit)")
            }
            guard !back.isAtTheEnd else {
                for minutes in stride(from: 0.0, to: entry.resetsAt!.timeIntervalSince(start) / 60, by: 7) { #expect(queue.obstacle(of: entry, start + minutes * 60) != nil, "\(entry) \(limit)") }
                continue
            }
            inPlace += 1
            #expect(queue.obstacle(of: entry, back.at) == nil && queue.obstacle(of: entry, back.at - 60) != nil, "\(entry) \(limit)")
        }
        #expect(inPlace > 100)
    }

    // spectra-scenario: account-queue / An account comes back / A skip without a known reset
    @Test func `A skip without a known reset ends at the place of the account`() {
        h.set()
        run("skip b")
        var queue = h.queue!
        queue.accounts[1].resetsAt = nil
        let back = queue.back(queue.accounts[1], h.clock)
        #expect(back?.at == resetOf[b] && back?.isAtTheEnd == false)
    }

    // spectra-scenario: account-queue / An account comes back / No longer in cswap
    @Test func `An account that cswap has lost comes back at no time`() {
        h.set()
        h.missing = [b]
        h.pass(minutes: 11)
        run("show")
        #expect(beside(b).hasSuffix("not in cswap any more") && drawing().contains("--- Resting ---"), "\(drawing())")
    }

    // spectra-scenario: account-queue / An account comes back / 5 hours that last longer than the week
    @Test func `The 5 hours can last longer than the week`() {
        (h.used[b], h.resets[b], h.five[b]) = (100, start + 2 * hour, (100, start + 4 * hour))
        h.set()
        #expect(beside(b).hasSuffix("100%  5 hours 100%, full, back \(at(start + 4 * hour)) at the end, resets \(at(start + 2 * hour))"), "\(block(b))")
    }

    @Test func `A full 5-hour window without an end has no time`() {
        h.set()
        var queue = h.queue!
        (queue.accounts[1].used5h, queue.accounts[1].resets5hAt) = (100, nil)
        #expect(queue.back(queue.accounts[1], h.clock) == nil)
    }

    @Test func `The reason says when it is the 5-hour window`() {
        h.five[b] = (98, start + 3 * hour)
        h.set()
        #expect(beside(b).contains("40%  5 hours 98%, at 98% or more, where it would be left again, back \(at(start + 3 * hour)) at its place"), "\(block(b))")
    }

    // spectra-scenario: account-limits / A queue with limits / Without a time
    @Test func `The limit is shown also when nobody knows when the account is back`() {
        h.set()
        run("limit b 85")
        h.missing = [b]
        h.pass(minutes: 11)
        run("show")
        #expect(beside(b).contains("not in cswap any more, until 85%"), "\(block(b))")
    }

    @Test func `A lost account rests also after its reset`() {
        h.resets[b] = start + 2 * hour
        h.set()
        h.missing = [b]
        h.pass(minutes: 11)
        run("show")
        h.readable = false
        h.clock = start + 3 * hour
        #expect(beside(b).hasSuffix("not in cswap any more") && drawing().contains("--- Resting ---"), "\(drawing())")
    }

    // MARK: - Where the queue leaves nobody

    // spectra-scenario: account-queue / The bar / Nobody leaves it
    @Test func `The target of a switch in advance and the last account of a round are not left`() {
        h.set { ($0.rules.leaveAt, $0.rules.exact) = (70, true) }
        #expect(block(a).contains("50%, until 70%") && !block(b).contains("until") && block(b).contains("████████░░░░░░░░░░░░  40%\n"), "\(drawing())")
        run("limit b 60")
        #expect(block(b).contains("40%, until 60%"), "\(drawing())")
        run("limit a 85")
        #expect(block(a).contains("its own limit of 85% does not count here") && block(a).contains("50%, until 70%"), "\(drawing())")
        h.set([a, c]) { $0.once = true }
        #expect(block(a).contains("until 85%") && block(c).contains("████░░░░░░░░░░░░░░░░  20%\n"), "\(drawing())")
        h.set([a, b]) { $0.once = true }
        #expect(block(b).contains("until 60%"), "\(drawing())")
    }

    // spectra-scenario: account-queue / The bar / Left while another one rests
    @Test func `The last account of a round can be left while another one rests`() {
        h.five[b] = (100, start + 3 * hour)
        h.set { $0.once = true }
        #expect(block(c).contains("20%, until 98%"), "\(drawing())")
    }

    // MARK: - Names

    @Test(arguments: ["98", "2nd"])
    func `A name is not shortened to a number or a place`(part: String) {
        let long = "\(part)@a.very.long.company.name.and.more.example.com"
        (h.keys, h.active) = ([a, long], a)
        (h.used[long], h.resets[long]) = (10, start + 5 * day)
        h.set()
        #expect(drawing().contains { $0.contains("2 \(long)   ") }, "\(drawing())")
    }

    // spectra-scenario: account-queue / Long names / The alias of another account
    @Test func `A name is not shortened to what means another account`() {
        let long = "work@a.very.long.company.name.example.com"
        (h.keys, h.active) = ([a, long, c], a)
        h.aliases = [c: "work"]
        (h.used[long], h.resets[long]) = (10, start + 5 * day)
        h.set()
        #expect(drawing().contains { $0.contains("2 \(long)   ") }, "\(drawing())")
        h.aliases = [long: "work"]
        h.set()
        #expect(drawing().contains { $0.contains("2 work   ") }, "\(drawing())")
    }

    @Test func `An account in use outside the queue is shortened too`() {
        let long = "firstname.lastname.research@university.example.com"
        h.keys = [a, b, long]
        (h.used[long], h.resets[long]) = (10, start + 5 * day)
        h.set([a, b])
        h.active = long
        h.pass(minutes: 11)
        run("show")
        #expect(drawing().contains { $0.contains("> 3 firstname.lastname.research   not in the queue") }, "\(drawing())")
    }

    @Test func `Fractions do not move the columns`() {
        h.used[a] = 97.5
        h.set()
        let columns = Set(drawing().compactMap { line in line.range(of: "%, until").map { line.distance(from: line.startIndex, to: $0.lowerBound) } })
        #expect(columns.count == 1 && drawing().contains { $0.contains(" 97.5%, until") }, "\(drawing())")
    }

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
        _ = h.subject.run(["limit", names[2], "85", "--last-day", "95", "--this-week"])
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
        #expect(halves.count == 2 && halves.allSatisfy { $0.contains("\n\nIn use  > 1 \(a)   ") && $0.contains("\n\nDefault limit: 98%") && $0.contains("\nReminders: none.") }, "\(halves)")
        #expect(halves[0].contains("Next      2 \(b)") && halves[0].contains("3rd       3 \(c)") && halves[1].contains("Next      3 \(c)") && halves[1].contains("3rd       2 \(b)"))
    }
}
