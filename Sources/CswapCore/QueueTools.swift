import Foundation

/// The two tools for the queue. They use the code of the `queue` command, and neither can switch an account.
public enum QueueTools {
    public static let showName = "cswap_queue"
    public static let changeName = "cswap_queue_change"

    public static let showDescription = """
        Show the user's queue of accounts: the order, which one is in use, what is left, when each resets (local time), which comes next, an open question, \
        whether it is paused and why, the rules and the last switches. Use it whenever the user asks about the queue, the order of the accounts or what comes next, \
        and show them the text. Changes nothing.
        """
    public static let changeDescription = """
        Change the user's queue of accounts. Only for a change that the user asked for in this conversation; call it with dryRun first when the user has not seen \
        the result yet. Actions: set (accounts in order, the account in use must be one of them; also to accept a new order; once: true for a queue that ends at its last account), \
        add (account, optional position; without one its reset gives the place), remove (account), move (account, position), rules (askAt, leaveAt, goOnWithoutAnswer), \
        pause, resume, stop. The answer has the queue before and after: show both to the user. No action switches an account.
        """

    private static let actions = ["set", "add", "remove", "move", "rules", "pause", "resume", "stop"]

    /// The input schema of the change tool.
    public static var changeSchema: [String: Any] {
        func property(_ type: String, _ text: String) -> [String: Any] { ["type": type, "description": text] }
        return [
            "type": "object", "required": ["action"], "additionalProperties": false,
            "properties": [
                "action": ["type": "string", "enum": actions, "description": "What to do."] as [String: Any],
                "accounts": ["type": "array", "items": ["type": "string"], "description": "For set: the email addresses in the order of use."] as [String: Any],
                "once": property("boolean", "For set: drop each account when it is left, and end at the last one."),
                "account": property("string", "For add, remove and move: the email address."),
                "position": property("integer", "For add and move: the place in the list, from 1."),
                "askAt": property("number", "For rules: the percentage of the week, 40 to 99, at which the user is asked first."),
                "leaveAt": property("number", "For rules: where a queue that goes on without an answer switches, 40 to 99.9, or 100 for the limit itself."),
                "goOnWithoutAnswer": property("boolean", "For rules. true only when the user said this clearly in this conversation, because later switches are then made without asking them. false: every switch needs an answer."),
                "dryRun": property("boolean", "For set, add, remove, move and rules: show the result and store nothing."),
            ] as [String: Any],
        ]
    }

    public static func show(_ queue: QueueSwitch) -> ToolOutput {
        let (text, json) = queue.show()
        return ToolOutput(texts: [text, json], isError: false)
    }

    /// `input` is the JSON object of the arguments.
    public static func change(_ queue: QueueSwitch, input: Data) -> ToolOutput {
        switch parse(input) {
        case .failure(let error): return ToolOutput(texts: [error.message], isError: true)
        case .success(let (change, dryRun)):
            let outcome = queue.change(change, dryRun: dryRun)
            return ToolOutput(texts: [outcome.line], isError: outcome.exit != .switched)
        }
    }

    /// Strict, because a parameter that is ignored would look like one that was carried out.
    static func parse(_ input: Data) -> Result<(QueueChange, dryRun: Bool), SwitchAtArgumentError> {
        func no(_ message: String) -> Result<(QueueChange, dryRun: Bool), SwitchAtArgumentError> { .failure(SwitchAtArgumentError(message: message)) }
        guard let values = (try? JSONSerialization.jsonObject(with: input)) as? [String: Any] else { return no("the input must be an object") }
        guard let action = values["action"] as? String, actions.contains(action) else { return no("action must be one of \(actions.joined(separator: ", "))") }
        let allowed: [String] = switch action {
        case "set": ["accounts", "once", "dryRun"]
        case "add", "move": ["account", "position", "dryRun"]
        case "remove": ["account", "dryRun"]
        case "rules": ["askAt", "leaveAt", "goOnWithoutAnswer", "dryRun"]
        default: []
        }
        if let other = values.keys.filter({ $0 != "action" && !allowed.contains($0) }).min() { return no("\(other) does not belong to the action \(action)") }

        var wrong: String?
        func value<T>(_ name: String, _ what: String, _ convert: (Any) -> T?) -> T? {
            guard let raw = values[name], !(raw is NSNull) else { return nil }
            let result = convert(raw)
            if result == nil, wrong == nil { wrong = "\(name) must be \(what)" }
            return result
        }
        // JSONSerialization gives numbers and booleans the same type.
        func isBoolean(_ raw: Any) -> Bool { (raw as? NSNumber).map { CFGetTypeID($0) == CFBooleanGetTypeID() } ?? false }
        func boolean(_ name: String) -> Bool? { value(name, "true or false") { isBoolean($0) ? $0 as? Bool : nil } }
        func number(_ name: String) -> Double? { value(name, "a number") { isBoolean($0) ? nil : $0 as? Double } }
        let account = value("account", "an email address") { $0 as? String }
        let position = value("position", "a whole number from 1") { isBoolean($0) ? nil : $0 as? Int }
        let accounts = value("accounts", "a list of email addresses") { $0 as? [String] }
        let once = boolean("once") ?? false, dryRun = boolean("dryRun") ?? false
        let rules = QueueChange.rules(askAt: number("askAt"), leaveAt: number("leaveAt"), goOn: boolean("goOnWithoutAnswer"))
        if let wrong { return no(wrong) }

        switch action {
        case "set": return accounts.map { .success((.set($0, once: once), dryRun)) } ?? no("set needs accounts, the list in the order of use")
        case "rules": return .success((rules, dryRun))
        case "pause": return .success((.pause, false))
        case "resume": return .success((.resume, false))
        case "stop": return .success((.stop, false))
        default: break
        }
        guard let account else { return no("\(action) needs account, the email address") }
        switch action {
        case "add": return .success((.add(account, place: position), dryRun))
        case "remove": return .success((.remove(account), dryRun))
        default: return position.map { .success((.move(account, place: $0), dryRun)) } ?? no("move needs position, the new place from 1")
        }
    }
}
