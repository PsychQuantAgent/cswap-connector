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

        /// One look and the reminder that it leads to.
        mutating func told() -> String? {
            look()
            return queue.remind(now)
        }

        mutating func remind(_ account: String = a, _ at: [Double] = [80, 95], beforeReset: Bool = false) {
            queue.limits.append(.init(account: AccountID(account), reminder: AccountReminder(at: at, beforeReset: beforeReset)))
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
    @Test func `An account that has reset goes to the end, and nothing is told`() {
        var world = World([a, b, c], resets: [b: start + 2 * day])
        world.remind(b, [], beforeReset: true)
        world.now = start + 3 * day
        world.resets[b] = start + 9 * day
        #expect(world.told() == nil)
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

    // MARK: - Reminders

    /// The percentages at which a reminder comes, while the week of a goes from 39% to 100%.
    func told(_ at: [Double], limit: AccountLimit? = nil, default leaveAt: Double = 98) -> [Double] {
        var world = World([a, b])
        world.queue.rules.leaveAt = leaveAt
        world.queue.limits = [.init(account: AccountID(a), always: limit, reminder: AccountReminder(at: at))]
        return stride(from: 39.0, through: 100, by: 0.5).filter { percent in
            world.used[a] = percent
            return world.told() != nil
        }
    }

    @Test func `A reminder comes at its percentages below the limit, once each`() {
        #expect(told([80, 95]) == [80, 95] && told([95, 80, 80]) == [80, 95] && told([45.3]) == [45.5])
        #expect(told([80, 90], limit: AccountLimit(85)) == [80] && told([85], limit: AccountLimit(85)) == [])
        #expect(told([60, 98, 99], default: 98) == [60] && told([99], default: 100) == [99] && told([80], default: 60) == [])
        #expect(told([]) == [], "without a reminder nothing is said")
    }

    // spectra-scenario: account-reminders / A percentage is reached / Two points between two breaks
    @Test func `One line covers all percentages that were passed`() {
        var world = World([a, b], [a: 79])
        world.remind()
        #expect(world.told() == nil)
        world.used[a] = 97
        #expect(world.told() != nil && world.told() == nil)
    }

    // spectra-scenario: account-queue / An account that would be left again / At 98 percent of its 5 hours
    @Test func `An account that would be left again at once is passed over`() {
        var world = World([a, b, c])
        world.five[b] = (98, start + 2 * 3600)
        world.look()
        #expect(world.queue.next(start)?.email == c && world.queue.obstacle(of: world.queue.accounts[1], start) == "at 98% or more, where it would be left again")
        world.five[b] = (97, start + 2 * 3600)
        world.look()
        #expect(world.queue.next(start)?.email == b)
    }

    // spectra-scenario: account-queue / An account that would be left again / Left at 60 percent
    @Test func `With a lower percentage the shown next account is the one that is taken`() {
        var world = World([a, b, c], [a: 60, b: 65, c: 20])
        world.queue.rules.leaveAt = 60
        #expect(world.queue.next(start)?.email == c)
        #expect(world.queue.due(accounts(queueList(active: a, world.used)), start) == .switchTo(AccountID(c), why: "\(a) had used 60%"))
        #expect(QueueText.show(world.queue, start).oneLine.contains("65% at 60% or more, where it would be left again,"))
        // At the limit itself, 99% is full.
        world.queue.rules.leaveAt = 100
        #expect(world.queue.next(start)?.email == b)
    }

    // spectra-scenario: account-reminders / Quota expires / Two days, one day, twelve hours
    @Test func `Quota that expires is told two days, one day and twelve hours before`() {
        var world = World([a, b], resets: [a: start + 5 * day, b: start + 50 * 3600])
        world.remind(b, [], beforeReset: true)
        let hours = [50.0, 47, 30, 23, 11, 10].filter { left in
            world.now = start + (50 - left) * 3600
            return world.told() != nil
        }
        #expect(hours == [47, 23, 11])
    }

    @Test func `Of several points that passed, one is told`() {
        var world = World([a, b], resets: [b: start + 20 * 3600])
        #expect(world.told() == nil, "without a reminder")
        world.remind(b, [], beforeReset: true)
        #expect(world.told()?.contains("\(b) has 95% left, which expires") == true)
        #expect(world.told() == nil)
    }

    @Test func `Quota that expires after that of the account in use is no reason`() {
        // Within the hour, both expire together.
        for hours in [30, 19.5] {
            var world = World([a, b], resets: [a: start + 20 * 3600, b: start + hours * 3600])
            world.remind(b, [], beforeReset: true)
            #expect(world.told() == nil)
        }
    }

    @Test func `Without an account that has enough left the reminder says so`() {
        var world = World([a, b], [a: 85, b: 94])
        world.remind()
        #expect(world.told()?.contains("No other account of the queue is offered now: \(b) (") == true)
    }

    @Test func `Unknown usage is no reason, and such an account is not offered`() {
        var world = World([a, b], [a: nil])
        world.remind()
        #expect(world.queue.accounts[0].used7d == nil)
        #expect(world.told() == nil)
        world.used = [a: 90, b: nil]
        #expect(world.told() != nil)
        #expect(world.queue.obstacle(of: world.queue.accounts[1], start) == "usage unknown")
    }

    @Test func `A new week begins without told reminders`() {
        var world = World([a, b], [a: 85], resets: [b: resetOf[a]! + 3 * day])
        world.remind()
        #expect(world.told() != nil)
        world.now = resetOf[a]! + 60
        world.resets[a] = resetOf[a]! + 7 * day
        world.used[a] = 1
        #expect(world.told() == nil)
        #expect(world.queue.accounts.first { $0.email == a }.map { $0.asked.isEmpty && $0.askedAt == nil } == true)
    }

    // MARK: - Who is in use

    // spectra-scenario: account-queue / After a restart / Everything is in the file
    @Test func `What was told is known after a restart`() throws {
        var world = World([a, b], [a: 82])
        world.remind()
        #expect(world.told() != nil)
        let store = QueueStore(folder: temporaryDirectory())
        store.save(world.queue)
        let limits = world.queue.limits
        world.queue = try #require(store.queue)
        // They are in a file of their own.
        world.queue.limits = limits
        #expect(world.told() == nil)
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
