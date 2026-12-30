import Foundation
import Testing
@testable import CswapCore

/// The rules of the queue as a function of a list and a time. Nothing here reads or starts anything.
struct QueueLookTests {
    let day: TimeInterval = 86400

    /// A queue and what cswap would say about its accounts.
    struct World {
        var queue: Queue
        var now = start
        var active: String? = a
        var used: [String: Double?]
        var resets: [String: Date?] = [:]
        var five: [String: (used: Double, reset: Date)] = [:]

        init(_ emails: [String] = [a, b, c], _ used: [String: Double?] = [:], resets: [String: Date?] = [:]) {
            queue = Queue(emails, inUse: a, now: start)
            self.used = used
            self.resets = resets
            look()
        }

        mutating func look() {
            queue = queue.noting(accounts(queueList(active: active, used, resets: resets, five: five)), now).queue
        }

        /// One look and the question that it leads to.
        mutating func ask() -> Queue.Question? {
            look()
            return queue.ask(now)
        }
    }

    // MARK: - The order

    // spectra-scenario: account-queue / A full account / The full account is passed over
    @Test func `A full account is passed over and keeps its place`() {
        let world = World([a, b, c], [b: 99, c: 20])
        #expect(world.queue.next(start)?.email == c)
        #expect(world.queue.emails == [a, b, c])
    }

    // spectra-scenario: account-queue / An account at its 5-hour limit / Passed over until the reset
    @Test func `An account at its 5-hour limit is offered again after the reset`() {
        var world = World([a, b, c])
        world.five[b] = (100, start + 1800)
        world.look()
        #expect(world.queue.next(start)?.email == c && world.queue.obstacle(of: world.queue.accounts[1], start) == "5-hour limit")
        #expect(world.queue.emails == [a, b, c])
        #expect(world.queue.next(start + 31 * 60)?.email == b)
    }

    // spectra-scenario: account-queue / An account at its 5-hour limit / A window that has not begun
    @Test func `A 5-hour window without a reset time has not begun`() {
        let list = accounts(listJSON(active: a, [Row(email: a, seven: 50, sevenResets: SwitchAt.timestamp(resetOf[a]!)),
                                                 Row(email: b, five: 0, seven: 5, fiveResets: "", sevenResets: SwitchAt.timestamp(resetOf[b]!))]))
        let queue = Queue([a, b], inUse: a, now: start).noting(list, start).queue
        #expect(queue.accounts[1].used5h == 0 && queue.accounts[1].resets5hAt == nil)
        #expect(queue.next(start)?.email == b && queue.refusal(of: AccountID(b), start) == nil)
        #expect(UsageReading(list[1], now: start) == .known(5))
    }

    // spectra-scenario: account-queue / A weekly reset / The account that reset goes to the end
    @Test func `An account that has reset goes to the end, and nothing is asked`() {
        var world = World([a, b, c], resets: [b: start + 2 * day])
        world.now = start + 3 * day
        world.resets[b] = start + 9 * day
        #expect(world.ask() == nil)
        #expect(world.queue.emails == [a, c, b])
        #expect(world.queue.newOrder == nil && world.queue.state == .running)
    }

    @Test func `Several resets keep their order, also after a long time without a look`() {
        var world = World()
        world.now = start + 5.5 * day
        world.resets = [a: start + 11 * day, b: start + 12 * day]
        world.look()
        #expect(world.queue.emails == [c, a, b])
        world.now = start + 40 * day
        world.resets = [a: nil, b: nil, c: nil]
        world.look()
        #expect(world.queue.accounts.allSatisfy { $0.resetsAt! > world.now })
        #expect(world.queue.newOrder == nil)
    }

    // spectra-scenario: account-queue / A weekly reset / Missed for more than a week
    @Test func `After missed weeks the last reset of each account counts`() {
        var world = World()
        world.now = start + 11.5 * day
        world.resets = [a: start + 18 * day, b: start + 12 * day, c: start + 13 * day]
        world.look()
        #expect(world.queue.emails == [b, c, a])
        #expect(world.queue.newOrder == nil)
        // The same when cswap gives no times.
        world = World()
        world.now = start + 11.5 * day
        world.resets = [a: nil, b: nil, c: nil]
        world.look()
        #expect(world.queue.emails == [b, c, a])
    }

    // spectra-scenario: account-queue / An extra reset / A week later before the old time has passed
    @Test func `A reset that moves by a week before its time is not over`() {
        var world = World()
        world.resets[a] = resetOf[a]! + 7 * day
        world.look()
        #expect(world.queue.emails == [a, b, c])
        #expect(world.queue.untold?.text.contains("the order is now \(b), \(c), \(a);") == true)
    }

    // spectra-scenario: account-queue / An extra reset / The new order is only proposed
    @Test func `An extra reset proposes a new order and changes nothing`() {
        var world = World()
        world.resets[c] = start + day
        world.look()
        #expect(world.queue.emails == [a, b, c])
        #expect(world.queue.untold?.text.contains("the order is now \(c), \(a), \(b);") == true)
        world.queue.markTold()
        world.look()
        #expect(world.queue.untold == nil && world.queue.newOrder != nil)
    }

    @Test func `A reset that moves by minutes or does not change the order is no news`() {
        var world = World()
        world.resets = [a: resetOf[a]! + 1200, c: start + 6.5 * day]
        world.look()
        #expect(world.queue.newOrder == nil && world.queue.emails == [a, b, c])
        #expect(world.queue.accounts[2].resetsAt == start + 6.5 * day)
    }

    // MARK: - Reasons to ask

    /// The percentages at which a queue with these rules asks, while the week of a goes from 39% to 100%.
    func asksAt(_ change: (inout Queue.Rules) -> Void = { _ in }) -> [Double] {
        var world = World([a, b])
        change(&world.queue.rules)
        return stride(from: 39.0, through: 100, by: 0.5).filter { percent in
            world.used[a] = percent
            return world.ask() != nil
        }
    }

    // spectra-scenario: account-queue / The percentage is reached / Asked at 80, 95 and 98
    @Test func `It asks at 80, at 95 and at 98 percent, once each`() {
        var world = World([a, b])
        let asked = [79.0, 81, 90, 96, 97.5, 98, 99, 100].map { percent -> Bool in
            world.used[a] = percent
            return world.ask() != nil
        }
        #expect(asked == [false, true, false, true, false, true, false, false])
        #expect(world.queue.question?.to.stored == b)
        #expect(asksAt() == [80, 95, 98])
    }

    // spectra-scenario: account-queue / Points that coincide or are out of order / Each once, in rising order
    @Test func `Each different point up to the percentage to leave at gives one question`() {
        #expect(asksAt { $0.askAt = 97 } == [95, 97, 98])
        #expect(asksAt { $0.askAt = 95 } == [95, 98])
        #expect(asksAt { $0.askAt = 98 } == [95, 98])
        #expect(asksAt { $0.leaveAt = 90 } == [80, 90])
        #expect(asksAt { $0.leaveAt = 95 } == [80, 95])
        #expect(asksAt { $0.leaveAt = 60 } == [60])
        #expect(asksAt { $0.leaveAt = 99.5 } == [80, 95, 99.5])
        #expect(asksAt { $0.leaveAt = 100 } == [80, 95])
    }

    // spectra-scenario: account-queue / A queue that goes on does not ask where it switches / 80 and 95 only
    @Test func `A queue that goes on asks only before it switches`() {
        func goesOn(_ leaveAt: Double) -> [Double] { asksAt { ($0.goOnWithoutAnswer, $0.leaveAt) = (true, leaveAt) } }
        #expect(goesOn(98) == [80, 95] && goesOn(100) == [80, 95] && goesOn(95) == [80] && goesOn(60) == [])
    }

    // spectra-scenario: account-queue / Several points passed between two breaks / One question from 79 to 98
    @Test func `One question covers all percentages that were passed`() {
        var world = World([a, b], [a: 79])
        #expect(world.ask() == nil)
        world.used[a] = 98
        #expect(world.ask() != nil && world.ask() == nil)
    }

    // spectra-scenario: account-queue / An account that would be left again / At 98 percent of its 5 hours
    @Test func `An account that would be left again at once is passed over`() {
        var world = World([a, b, c])
        world.five[b] = (98, start + 2 * 3600)
        world.look()
        #expect(world.queue.next(start)?.email == c && world.queue.obstacle(of: world.queue.accounts[1], start) == "at 98% or more, where it would be left again")
        #expect(world.queue.refusal(of: AccountID(b), start)?.line == "not switched: \(b) has used 98%, and the queue leaves an account at 98%")
        world.five[b] = (97, start + 2 * 3600)
        world.look()
        #expect(world.queue.next(start)?.email == b && world.queue.refusal(of: AccountID(b), start) == nil)
    }

    // spectra-scenario: account-queue / An account that would be left again / Left at 60 percent
    @Test func `With a lower percentage the shown next account is the one that is taken`() {
        var world = World([a, b, c], [a: 60, b: 65, c: 20])
        (world.queue.rules.leaveAt, world.queue.rules.goOnWithoutAnswer) = (60, true)
        #expect(world.queue.next(start)?.email == c)
        #expect(world.queue.due(accounts(queueList(active: a, world.used)), start) == .switchTo(AccountID(c), why: "\(a) had used 60%"))
        #expect(QueueText.show(world.queue, start).contains("passed over: at 60% or more, where it would be left again"))
        // At the limit itself, 99% is full.
        world.queue.rules.leaveAt = 100
        #expect(world.queue.next(start)?.email == b)
    }

    // spectra-scenario: account-queue / Two points passed / Only the latest point is asked
    @Test func `Of several points that passed, one is asked`() {
        var world = World([a, b], resets: [b: start + 20 * 3600])
        #expect(world.ask()?.to.stored == b)
        #expect(world.ask() == nil)
        world.now = start + 7 * 3600
        #expect(world.ask() == nil)
        world.now = start + 8 * 3600
        #expect(world.ask() != nil)
        #expect(world.ask() == nil)
    }

    @Test func `Quota that expires after that of the account in use is no reason`() {
        var world = World([a, b], resets: [a: start + 20 * 3600, b: start + 30 * 3600])
        #expect(world.ask() == nil)
        // Within the hour, both expire together.
        var together = World([a, b], resets: [a: start + 20 * 3600, b: start + 19.5 * 3600])
        #expect(together.ask() == nil)
    }

    // spectra-scenario: account-queue / Little is left / Six percent are not offered
    @Test func `Without an account that has enough left nothing is asked yet`() {
        var world = World([a, b], [a: 85, b: 94])
        #expect(world.ask() == nil)
        world.used[b] = 5
        #expect(world.ask()?.to.stored == b)
    }

    // spectra-scenario: account-queue / Unknown usage / An old reading decides nothing
    @Test func `Unknown usage is no reason, and such an account is not offered`() {
        var world = World([a, b], [a: nil])
        #expect(world.queue.accounts[0].used7d == nil)
        #expect(world.ask() == nil)
        world.used = [a: 90, b: nil]
        #expect(world.ask() == nil)
        #expect(world.queue.obstacle(of: world.queue.accounts[1], start) == "usage unknown")
    }

    // spectra-scenario: account-queue / Shortly before the reset / The last hour
    @Test func `In the last hour before its reset an account may be used up`() {
        var world = World([a, b], [a: 97], resets: [a: start + 50 * 60])
        #expect(world.ask() == nil)
        world = World([a, b], [a: 97], resets: [a: start + 70 * 60])
        #expect(world.ask() != nil)
    }

    // spectra-scenario: account-queue / The 5-hour window / A reset within the hour is waited for
    @Test func `The 5-hour window counts only when its reset is more than an hour away`() {
        var soon = World([a, b])
        soon.five[a] = (96, start + 50 * 60)
        #expect(soon.ask() == nil)
        var later = World([a, b])
        later.five[a] = (96, start + 3 * 3600)
        #expect(later.ask()?.text.contains("96% of its 5 hours") == true)
        #expect(later.ask() == nil)
        // The next window is another one.
        later.now = start + 6 * 3600
        later.five[a] = (96, start + 9 * 3600)
        #expect(later.ask() != nil)
    }

    @Test func `A new week begins without asked points`() {
        var world = World([a, b], [a: 85], resets: [b: resetOf[a]! + 3 * day])
        #expect(world.ask() != nil)
        world.now = resetOf[a]! + 60
        world.resets[a] = resetOf[a]! + 7 * day
        world.used[a] = 1
        #expect(world.ask() == nil && world.queue.question == nil)
        #expect(world.queue.accounts.first { $0.email == a }.map { $0.asked.isEmpty && $0.askedAt == nil } == true)
    }

    // MARK: - Who is in use

    // spectra-scenario: account-queue / After a restart / Everything is in the file
    @Test func `What was asked is known after a restart`() throws {
        var world = World([a, b], [a: 82])
        #expect(world.ask() != nil)
        let store = QueueStore(folder: temporaryDirectory())
        store.save(world.queue)
        world.queue = try #require(store.queue)
        #expect(world.ask() == nil)
        #expect(world.queue.state == .running)
    }

    @Test func `No active account changes nothing, another one pauses`() {
        var world = World()
        world.active = nil
        world.look()
        #expect(world.queue.state == .running && world.queue.inUse.stored == a)
        world.active = c
        world.look()
        #expect(world.queue.state == .paused && world.queue.inUse.stored == c)
        #expect(world.queue.untold?.text == "the account in use was changed by hand, from \(a) to \(c)")
        world.active = b
        world.look()
        #expect(world.queue.state == .paused && world.queue.inUse.stored == b)
    }

    @Test func `An account that cswap no longer lists is passed over`() {
        var queue = Queue([a, b, c], inUse: a, now: start)
        queue = queue.noting(accounts(queueList(active: a, [:], missing: [b])), start).queue
        #expect(queue.next(start)?.email == c)
        #expect(queue.obstacle(of: queue.accounts[1], start) == "not in cswap any more")
    }

    @Test func `Accounts that reset together are named as pairs, whatever their place`() {
        let world = World([a, b, c], resets: [c: resetOf[a]! + 1200])
        #expect(world.queue.together.map { [$0.0.stored, $0.1.stored] } == [[a, c]])
    }
}
