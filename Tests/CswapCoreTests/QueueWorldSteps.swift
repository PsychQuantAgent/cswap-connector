import Foundation
@testable import CswapCore

extension QueueWorld {
    // MARK: - Steps

    func step() {
        stopsAfter = chance(20) ? Int.random(in: 0...3, using: &random) : nil
        h.readable = !chance(8)
        isSlow = false
        h.behaviour = chance(25) ? [pick([.fails, .timesOut, .worksButTimesOut])] : []
        let before = calls.count, wasByHand = byHand
        if stopsAfter == nil, chance(10) { meanwhile() }
        something()
        if let saved {
            restore(saved)
            checkUnseen()
        }
        // Nothing takes effect more than ten minutes after its start.
        if calls.count > before, calls.last!.worked == nil, !calls.last!.isKnown, h.clock < calls.last!.at + 600, chance(50) {
            late = (calls.count - 1, calls.last!.at + 60)
            wait(0)
        }
        stopsAfter = nil
        if calls.count > before, calls.last!.byQueue, byHand == wasByHand { byHand = 0 }
        checkHistory()
        checkLock()
        if chance(15) { note("settle"); settle() }
    }

    func note(_ text: String) {
        steps.append("\(Int(h.clock.timeIntervalSince(start))) s: \(text)\(stopsAfter.map { ", stopped at moment \($0)" } ?? "")\(h.readable ? "" : ", cswap cannot be read")\(h.behaviour.isEmpty ? "" : ", \(h.behaviour[0])")")
    }

    func something() {
        if isNew, chance(60) {
            change(.set(h.keys.shuffled(using: &random), once: chance(20)))
            return change(.rules(askAt: nil, leaveAt: nil, goOn: chance(70)))
        }
        switch Int.random(in: 0..<100, using: &random) {
        case ..<28: pass()
        case ..<48: look { note("launchd"); launchd() }
        case ..<62: look(answer)
        case ..<66: look { note("show"); _ = h.subject.show() }
        case ..<71:
            look {
                let line = h.breakLine()
                note("a break: \(line ?? "nothing")")
                line.map(asked)
            }
        case ..<76: hand()
        case ..<82: dialog()
        case ..<87: switchAt()
        default: change(randomChange())
        }
    }

    /// When these read cswap, the queue knows then which account is in use.
    func look(_ step: () -> Void) {
        let before = h.reads
        step()
        if h.reads > before, h.readable, saved == nil { looked() }
    }

    /// Another process does something while this one waits for cswap, which it does without the lock.
    func meanwhile() {
        wait(301)
        h.readable = true
        h.onRead = { [unowned self] in
            note("during that read")
            checkLock()
            switch Int.random(in: 0..<4, using: &random) {
            case 0: launchd()
            case 1: answer()
            case 2: hand()
            default: change(randomChange())
            }
        }
        note("show")
        _ = h.subject.show()
        // Without a queue it reads nothing, and later reads can have the lock.
        h.onRead = nil
    }

    func wait(_ seconds: Double) {
        h.clock += seconds
        checkUnseen()
        guard let (index, at) = late, h.clock >= at else { return }
        late = nil
        guard index == calls.count - 1 else { return }
        h.active = calls[index].to
        // Counted from its start, because nobody can see when it took effect.
        worked(calls[index].at)
        checkUnseen()
    }

    func pass() {
        let seconds = pick([20, 60, 120, 120, 180, 180, 180, 300, 600, 3600, 8 * 3600, 3 * 86400, 17 * 86400])
        wait(Double(seconds))
        for id in h.keys {
            if chance(50) { h.used[id] = .some(pick(id == h.active ? [50, 82, 96, 99, 99, 100] : [5, 20, 50, 50, 82, 91, 98, 99, nil] as [Double?])) }
            if h.resets[id] == .some(nil) || chance(3) { h.resets[id] = h.clock + Double(Int.random(in: 1...7, using: &random)) * 86400 }
        }
        nextWeeks()
        if chance(10) { h.keys.shuffle(using: &random) }
        if chance(20), h.resets[h.active!] != .some(nil) { h.stop(h.active!) }
        note("time passes, used \(h.keys.map { "\($0.prefix(1)) \(h.used[$0]!.map { String(Int($0)) } ?? "?")" }.joined(separator: ", "))")
    }

    func nextWeeks() {
        for id in h.keys {
            guard let reset = h.resets[id], let reset, reset <= h.clock else { continue }
            h.used[id] = 0
            let weeks = (h.clock.timeIntervalSince(reset) / Queue.week).rounded(.down) + 1
            h.resets[id] = .some(chance(20) ? nil : reset + weeks * Queue.week)
        }
    }

    func hand() {
        let to = pick(h.keys)
        note("someone switches to \(to)")
        guard to != h.active else { return }
        h.active = to
        taken(to)
    }

    /// In a terminal. While it waits, everything else goes on.
    func switchAt() {
        let from = h.active!, to = pick(h.keys.filter { $0 != from }), percent = pick([60.0, 90, 98])
        note("switch-at \(Int(percent)), from \(from) to \(to)")
        let act = Act.switchAt(from: from, to: to), before = calls.count, handsBefore = byHand
        self.act = act
        let sleep = { [unowned self] (seconds: TimeInterval) in
            self.act = .other
            if isSlow { h.readable = true; isSlow = false }
            wait(seconds)
            if saved == nil, chance(10) {
                note("while switch-at waits")
                switch Int.random(in: 0..<3, using: &random) {
                case 0: launchd()
                case 1: answer()
                default: hand()
                }
            }
            self.act = act
        }
        let options = SwitchAtOptions(from: from, to: to, at: percent, until: h.clock + 1200, interval: 60, dryRun: false)
        let outcome = SwitchAt(reader: h.reader, switcher: AccountSwitcher(runner: h), now: { [h] in h.clock }, sleep: sleep, log: { _ in }, store: h.store, announce: { _ in })
            .run(options, limits: LimitErrorSearch(folder: h.logs.folder))
        self.act = .other
        steps.append("  \(outcome.line)")
        guard saved == nil, byHand == handsBefore else { return }
        for index in before..<calls.count where calls[index].isKnown { calls[index].hasFailed = true }
    }

    func launchd() {
        act = .launchd
        _ = h.subject.step()
        act = .other
    }

    func answer() {
        let account = pick(h.keys)
        note("the user agrees to \(account)")
        act = .answer(account)
        let before = calls.count
        let outcome = h.subject.answer(account)
        act = .other
        if outcome == QueueSwitch.busy { fail("it has waited for its own lock") }
        if calls.count > before, saved == nil, outcome.line.hasPrefix("not switched: ") || calls.last!.isKnown { calls[calls.count - 1].hasFailed = true }
        if outcome.exit == .switched, h.active != account { fail("said to be switched: \(outcome.line)") }
    }

    func randomChange() -> QueueChange {
        if isPaused || h.queue?.state == .paused, chance(50) { return .resume }
        return switch Int.random(in: 0..<16, using: &random) {
        case 0..<3: .set(chance(70) ? h.keys.shuffled(using: &random) : [h.active!] + h.keys.filter { $0 != h.active }.prefix(1), once: chance(25))
        case 3..<5: .add(pick(h.keys), place: chance(50) ? 1 : nil)
        case 5: .remove(pick(h.keys))
        case 6..<8: .move(pick(h.keys), place: Int.random(in: 1...3, using: &random))
        case 8..<13: .rules(askAt: nil, leaveAt: pick([60, 90, 98, 100]), goOn: chance(85))
        case 13: .pause
        case 14: .stop
        default: .resume
        }
    }

    /// Whether `set` makes a new queue now. One that goes round once ends after a switch by hand.
    var isNew: Bool { h.queue.map { $0.state == .ended || $0.once && !holding.contains(h.active!) } ?? true }

    func change(_ change: QueueChange) {
        note("\(change)")
        let wasNew = isNew, outcome = h.subject.change(change)
        if outcome == QueueSwitch.busy { fail("it has waited for its own lock") }
        // What was not stored is no change, although the program was not stopped at once.
        if outcome.exit == .switched, saved == nil { changed(change, isNew: wasNew) }
    }

    func changed(_ change: QueueChange, isNew: Bool) {
        changes += 1
        switch change {
        case .set(let accounts, _):
            members = Set(accounts)
            left = isNew ? [:] : left.filter { members.contains($0.key) }
            // One that goes round once can end during the change, when that sees its last switch.
            if isNew || goesOn && h.queue?.rules.goOnWithoutAnswer == false { goesOn = false; isPaused = false; hold() }
        case .add(let account, _):
            members.insert(account)
            left[account] = nil
        case .remove(let account):
            members.remove(account)
            left[account] = nil
        case .move: break
        case .rules(_, _, let goOn): goesOn = goOn ?? goesOn
        case .pause: isPaused = true
        case .resume: isPaused = false; hold()
        case .stop:
            members = []
            left = [:]
            goesOn = false
            // The next queue does not know a switch that the stopped one has started.
            if late != nil || h.active == calls.last?.to { byHand += 1 }
        }
    }

    /// The user goes on from the account in use, and a switch that was started can still take effect.
    func hold() {
        looked()
        holding = [h.active!]
        if let last = calls.last, last.worked == nil, h.clock < last.at + 600 { holding.insert(last.to) }
        hasResumed = true
    }

    /// The tool asks, something happens or not, and the user says yes.
    func dialog() {
        let action = pick([["action": "resume"], ["action": "rules", "goOnWithoutAnswer": true], ["action": "rules", "leaveAt": 60.0],
                           ["action": "set", "accounts": h.keys.shuffled(using: &random)], ["action": "add", "account": pick(h.keys)]] as [[String: Any]])
        let input = Data(jsonString(action).utf8), stops = stopsAfter, change = try! QueueTools.parse(input).get().0
        func isDone(_ step: ToolStep) -> Bool {
            guard case .done(let output) = step else { return false }
            return !output.isError && output.texts[0].contains("After:") && saved == nil
        }
        stopsAfter = nil
        note("the tool asks about \(jsonString(action))")
        let wasNew = isNew, first = QueueTools.change(h.subject, input: input)
        guard case .ask(let asked) = first else {
            if isDone(first) { changed(change, isNew: wasNew) }
            return
        }
        let seen = (changes: changes, active: h.active)
        if chance(60) { h.readable = true; something() }
        stopsAfter = stops
        note("yes")
        let isNewNow = isNew
        guard isDone(QueueTools.change(h.subject, input: input, answer: DialogAnswer(.yes, to: asked))) else { return }
        if seen.changes != changes, !(wasNew && isNewNow) { fail("a yes was used for a queue that the user has changed since") }
        if h.readable, seen.active != h.active { fail("a yes was used although another account is in use") }
        changed(change, isNew: isNewNow)
    }
}
