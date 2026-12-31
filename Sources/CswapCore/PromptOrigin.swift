import Foundation

/// Who wrote a prompt, as far as its beginning tells. Claude Code gives a hook the text and nothing about where it comes from.
enum PromptOrigin: Equatable {
    /// Also every other prompt that is not recognised, such as one of another plugin.
    case user
    /// The message with which this plugin wakes a stopped session.
    case switchMessage
    /// Claude Code goes on by itself at the reset (seen in 2.1.358).
    case continuation
    /// A message of another session, an agent or a teammate, or a task notification.
    case other

    private static let others = ["Another Claude session sent a message:", "<cross-session-message", "<agent-message", "<teammate-message", "<task-notification"]

    init(_ prompt: String?) {
        let start = prompt?.drop(while: \.isWhitespace) ?? ""
        if start.hasPrefix(SwitchNotice.heading) {
            self = .switchMessage
        } else if start.hasPrefix("Your claude.ai usage limit has reset.") {
            self = .continuation
        } else {
            self = Self.others.contains { start.hasPrefix($0) } ? .other : .user
        }
    }
}
