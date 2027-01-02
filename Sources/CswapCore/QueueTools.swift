import Foundation

/// What the user has to agree to in a dialog.
public struct Agreement: Equatable, Sendable {
    /// What they see. Its numbers are rounded, so it does not tell every two changes apart.
    public let text: String
    /// What a yes counts for: this change of this queue.
    public let subject: String

    private static let weekEnd = " | the week ends at "

    /// `end`: of the week that a change is for, or nil.
    static func subject(_ change: String, end: Date?) -> String { change + (end.map { "\(weekEnd)\($0.timeIntervalSince1970)" } ?? "") }

    /// Whether both are about the same. cswap can report the end of one week some seconds apart.
    static func isSame(_ one: String, _ other: String) -> Bool {
        let parts = [one, other].map { $0.components(separatedBy: weekEnd) }, ends = parts.map { $0.count == 2 ? TimeInterval($0[1]) : nil }
        guard let first = ends[0], let second = ends[1] else { return one == other }
        return parts[0][0] == parts[1][0] && abs(first - second) <= Queue.sameReset
    }

    /// For a client that repeats the call with the answer: when it was asked, and what the answer counts for.
    public func state(_ now: Date) -> String { "\(now.timeIntervalSince1970) \(subject)" }
}

/// The user's answer in the dialog, with what it was an answer to.
public struct DialogAnswer: Equatable, Sendable {
    public enum Reply: Sendable { case yes, no, closed }

    /// How long an answer counts after its dialog was requested.
    public static let validity: TimeInterval = 3600

    let reply: Reply
    let subject: String
    let isLate: Bool

    /// `seconds`: how long after the dialog was requested.
    public init(_ reply: Reply, about subject: String, after seconds: TimeInterval = 0, validity: TimeInterval = validity) {
        self.reply = reply
        self.subject = subject
        isLate = seconds > validity
    }

    /// `state` is what `Agreement.state` gave to the client. Without a time in it, the answer is late.
    public init(_ reply: Reply, state: String, _ now: Date, validity: TimeInterval) {
        let parts = state.split(separator: " ", maxSplits: 1).map(String.init)
        self.init(reply, about: parts.last ?? "", after: now.timeIntervalSince1970 - (parts.first.flatMap { TimeInterval($0) } ?? -.infinity), validity: validity)
    }

    init(_ reply: Reply, to asked: Agreement, after seconds: TimeInterval = 0) { self.init(reply, about: asked.subject, after: seconds) }
}

/// What a call of the change tool comes to: its result, or what the user must agree to first.
public enum ToolStep: Equatable, Sendable {
    case done(ToolOutput)
    case ask(Agreement)
}

/// The two tools for the queue. They use the code of the `queue` command, and neither can switch an account.
public enum QueueTools {
    public static let showName = "cswap_queue"
    public static let changeName = "cswap_queue_change"

    public static let showDescription = """
        Show the user's queue of accounts: the order, which one is in use, what is used, when each resets (local time), which comes next, \
        whether it is paused and why, the limits, the reminders and the last switches. Use it whenever the user asks about the queue, the order of the accounts or what comes next, \
        and show them the text. Changes no setting and switches nothing.
        """
    public static let changeDescription = """
        Change the user's switch queue: at the limit of the account in use it switches to the next one by itself. Only for a change that the user asked for in this conversation; call it with dryRun first when the user has not seen \
        the result yet. Actions: set (accounts in order, the account in use must be one of them; also to accept a new order; once: true for a queue that ends at its last account), \
        add (account, optional position; without one its reset gives the place), remove (account), move (account, position), limit (account, limitAt, lastDayAt, lastHourAt, onlyThisWeek, noLimit: how much of its week one account may be used), \
        skip (account: leave it out until its weekly reset; it keeps its place. For \"not this time\", and when it is not clear, use this and not remove), defaultLimit (limitAt: the limit of every account without one of its own), \
        remind (account, remindAt, remindBeforeReset, noReminder: a reminder on one account. It only tells the user something, and the switch comes at the limit all the same. Without one nothing is said, so set it only when the user asks for it), \
        undo (take back the last change, also a pause, resume or stop), pause, resume, stop. A dialog asks the user before a queue is set up or goes on, and before another account, order or limit comes into a running one; when they say no, do not try it another way. The answer has the queue before and after: show both to the user. No action switches an account.
        """

    private static let actions = ["set", "add", "remove", "move", "limit", "defaultLimit", "remind", "skip", "undo", "pause", "resume", "stop"]

    /// The input schema of the change tool.
    public static var changeSchema: [String: Any] {
        func property(_ type: String, _ text: String) -> [String: Any] { ["type": type, "description": text] }
        return [
            "type": "object", "required": ["action"], "additionalProperties": false,
            "properties": [
                "action": ["type": "string", "enum": actions, "description": "What to do."] as [String: Any],
                "accounts": ["type": "array", "items": ["type": "string"], "description": "For set: the accounts in the order of use, each by its number in cswap, its alias or its email address. An email address that two accounts have is refused; use the number then."] as [String: Any],
                "once": property("boolean", "For set: drop each account when it is left, and end at the last one."),
                "account": property("string", "For add, remove, move, limit, remind and skip: the number in cswap, the alias or the email address."),
                "position": property("integer", "For add and move: the place in the list, from 1."),
                "limitAt": property("number", "For limit: how much of its week this account may be used, 10 to 99.9, or 100 for the limit itself. The queue then leaves it there, and does not offer it from there on. For defaultLimit: the same for every account without a limit of its own, 40 to 99.9, or 100 (98 when nobody has set it). Only a percentage that the user named."),
                "lastDayAt": property("number", "For limit: the same for the last 24 hours before its weekly reset (default: limitAt)."),
                "lastHourAt": property("number", "For limit: the same for the last hour before its weekly reset (default 100)."),
                "onlyThisWeek": property("boolean", "For limit: only until the next weekly reset of the account; then the lasting limit holds again."),
                "noLimit": property("boolean", "For limit: true removes the limit. With onlyThisWeek it removes the one for this week, and a skip."),
                "remindAt": ["type": "array", "items": ["type": "number"], "description": "For remind: percentages of its week, 1 to 99.9, at which the user is told once while this account is in use. Only ones that the user named."] as [String: Any],
                "remindBeforeReset": property("boolean", "For remind: also tell 2 days, 1 day and 12 hours before its quota expires, while another account is in use."),
                "noReminder": property("boolean", "For remind: true removes the reminder."),
                "dryRun": property("boolean", "For every action but pause, resume and stop: show the result and store nothing."),
            ] as [String: Any],
        ]
    }

    public static func show(_ queue: QueueSwitch) -> ToolOutput {
        let (text, json) = queue.show()
        return ToolOutput(texts: [text, json], isError: false)
    }

    /// `input` is the JSON object of the arguments. After `.ask`, the same call with the user's `answer` ends it.
    /// No lock is held in between, so the change is worked out again: only what the user said yes to is stored.
    public static func change(_ queue: QueueSwitch, input: Data, answer: DialogAnswer? = nil) -> ToolStep {
        func done(_ text: String, isError: Bool) -> ToolStep { .done(ToolOutput(texts: [text], isError: isError)) }
        switch parse(input) {
        case .failure(let error): return done(error.message, isError: true)
        case .success(let (change, dryRun)):
            switch answer?.reply {
            case .no: return done("The user did not agree, so nothing was changed. Do not try it another way.", isError: false)
            // A session without a window closes it by itself.
            case .closed: return done("The dialog was closed without an answer, so nothing was changed. \(byCommand(change))", isError: false)
            case .yes where answer?.isLate == true: return done("nothing was changed, because the answer came more than one hour after the question; show the queue to the user and ask again", isError: true)
            case .yes, nil: break
            }
            var question: Agreement?
            let outcome = queue.change(change, dryRun: dryRun) { text, subject in
                guard let answer else {
                    question = text.map { Agreement(text: $0, subject: subject) }
                    return question.map { _ in "not asked yet" }
                }
                return Agreement.isSame(answer.subject, subject) ? nil : "nothing was changed, because the queue changed while the dialog was open; show it to the user and ask again"
            }
            return question.map { .ask($0) } ?? done(outcome.line, isError: outcome.exit != .switched)
        }
    }

    /// When the client has no dialog, or it failed.
    public static func cannotAsk(input: Data) -> ToolOutput {
        guard case .success(let (change, _)) = parse(input) else { return ToolOutput(texts: ["Nothing was changed."], isError: true) }
        return ToolOutput(texts: ["Nothing was changed: the user must confirm this in a dialog, and this client did not show one. \(byCommand(change))"], isError: true)
    }

    private static func byCommand(_ change: QueueChange) -> String {
        "The user can set it with the command `\(change.command)`; the cswap-switch skill says how to run it. Tell them so, and do not run it unless they then ask you to."
    }

    private static let noRules = "a queue has no rules any more: it switches by itself at the limits. leaveAt is now the action defaultLimit with limitAt, askAt is a reminder for one account, the action remind with remindAt, and goOnWithoutAnswer is gone"

    /// Strict, because a parameter that is ignored would look like one that was carried out.
    static func parse(_ input: Data) -> Result<(QueueChange, dryRun: Bool), SwitchAtArgumentError> {
        func no(_ message: String) -> Result<(QueueChange, dryRun: Bool), SwitchAtArgumentError> { .failure(SwitchAtArgumentError(message: message)) }
        guard let values = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else { return no("the input must be an object") }
        if values["action"] as? String == "rules" { return no(noRules) }
        guard let action = values["action"] as? String, actions.contains(action) else { return no("action must be one of \(actions.joined(separator: ", "))") }
        let allowed: [String] = switch action {
        case "set": ["accounts", "once", "dryRun"]
        case "add", "move": ["account", "position", "dryRun"]
        case "remove", "skip": ["account", "dryRun"]
        case "limit": ["account", "limitAt", "lastDayAt", "lastHourAt", "onlyThisWeek", "noLimit", "dryRun"]
        case "undo": ["dryRun"]
        case "defaultLimit": ["limitAt", "dryRun"]
        case "remind": ["account", "remindAt", "remindBeforeReset", "noReminder", "dryRun"]
        default: []
        }
        if let other = values.keys.filter({ $0 != "action" && !allowed.contains($0) }).min() { return no("\(other) does not belong to the action \(action)") }

        var wrong: String?
        func value<T>(_ name: String, _ what: String, _ convert: (Any) -> T?) -> T? {
            guard let raw = values[name] else { return nil }
            let result = convert(raw)
            if result == nil, wrong == nil { wrong = "\(name) must be \(what)" }
            return result
        }
        // JSONSerialization gives numbers and booleans the same type.
        func isBoolean(_ raw: Any) -> Bool { (raw as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false }
        func boolean(_ name: String) -> Bool? { value(name, "true or false") { isBoolean($0) ? $0 as? Bool : nil } }
        func number(_ name: String) -> Double? { value(name, "a number") { isBoolean($0) ? nil : $0 as? Double } }
        let account = value("account", "a text: a number of cswap, an alias or an email address") { $0 as? String }
        let position = value("position", "a whole number from 1") { isBoolean($0) ? nil : $0 as? Int }
        let accounts = value("accounts", "a list of texts, each a number of cswap, an alias or an email address") { $0 as? [String] }
        let once = boolean("once") ?? false, dryRun = boolean("dryRun") ?? false
        let remindAt = value("remindAt", "a list of numbers") { raw in (raw as? [Any]).flatMap { all in all.contains(where: isBoolean) ? nil : raw as? [Double] } }
        let beforeReset = boolean("remindBeforeReset") ?? false, noReminder = boolean("noReminder") ?? false
        let limitAt = number("limitAt"), lastDay = number("lastDayAt"), lastHour = number("lastHourAt")
        let week = boolean("onlyThisWeek") ?? false, noLimit = boolean("noLimit") ?? false
        if let wrong { return no(wrong) }

        switch action {
        case "set": return accounts.map { .success((.set($0, once: once), dryRun)) } ?? no("set needs accounts, the list in the order of use")
        case "defaultLimit": return limitAt.map { .success((.defaultLimit($0), dryRun)) } ?? no("defaultLimit needs limitAt, a percentage")
        case "undo": return .success((.undo, dryRun))
        case "pause": return .success((.pause, false))
        case "resume": return .success((.resume, false))
        case "stop": return .success((.stop, false))
        default: break
        }
        guard let account else { return no("\(action) needs account: its number in cswap, its alias or its email address") }
        switch action {
        case "add": return .success((.add(account, place: position), dryRun))
        case "remove": return .success((.remove(account), dryRun))
        case "skip": return .success((.skip(account), dryRun))
        case "remind":
            guard !noReminder || remindAt == nil && !beforeReset else { return no("remind needs either when to remind or noReminder: true") }
            return .success((.remind(account, noReminder ? nil : AccountReminder(at: remindAt ?? [], beforeReset: beforeReset)), dryRun))
        case "limit":
            guard noLimit != (limitAt != nil), !noLimit || lastDay == nil && lastHour == nil else { return no("limit needs either limitAt, a percentage, or noLimit: true") }
            return .success((.limit(account, limitAt.map { AccountLimit($0, lastDay: lastDay, lastHour: lastHour) }, week: week), dryRun))
        default: return position.map { .success((.move(account, place: $0), dryRun)) } ?? no("move needs position, the new place from 1")
        }
    }
}
