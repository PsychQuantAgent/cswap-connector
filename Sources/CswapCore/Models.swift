import Foundation

/// The only cswap JSON contract version this plugin understands.
public let supportedSchemaVersion = 1

/// One usage window (`fiveHour`, `sevenDay`, or a per-model `scoped` entry).
public struct UsageWindow: Decodable, Equatable, Sendable {
    public let pct: Double?
    public let resetsAt: String?
    /// Present only on `scoped` windows, e.g. "Fable".
    public let name: String?

    public init(pct: Double?, resetsAt: String?, name: String? = nil) {
        self.pct = pct
        self.resetsAt = resetsAt
        self.name = name
    }
}

public struct Usage: Decodable, Equatable, Sendable {
    public let fiveHour: UsageWindow?
    public let sevenDay: UsageWindow?
    public let scoped: [UsageWindow]?
}

public struct Plan: Decodable, Equatable, Sendable {
    public let label: String?
}

/// One row of `cswap list --json`. Only the fields this plugin reads are decoded.
public struct Account: Decodable, Equatable, Sendable {
    public let number: Int
    public let email: String
    /// Empty for a personal account. An older cswap leaves it out.
    let organizationUuid: String?
    let alias: String?
    public let active: Bool?
    public let plan: Plan?
    public let usageStatus: String?
    public let usage: Usage?
    /// How old `usage` is: cswap serves a reading for a few minutes before it asks again.
    public let usageAgeSeconds: Double?
    public let lastGoodUsage: Usage?
    public let lastGoodAgeSeconds: Double?
    public let usageError: String?
    /// When the stored login ends. cswap leaves it out when the login does not say.
    let loginExpiresAt: JSONValue?
    /// The account's own switch line, as cswap printed it. cswap reports it only
    /// when one is set. Not decoded as a number: a value of another type would
    /// otherwise fail the account list for tools and hooks that do not use it.
    public let threshold: JSONValue?
    /// cswap reports this key only for an account held out of rotation.
    let disabled: JSONValue?

    public var isDisabled: Bool { disabled == .bool(true) }
}

/// `schemaVersion` exactly as cswap printed it. Decoded loosely so that a value
/// of the wrong type (for example the string "2") still reaches the version
/// check and gets the unsupported-version message, instead of failing to decode
/// and looking like output that was not JSON.
enum SchemaVersionValue: Decodable, Equatable, Sendable {
    case integer(Int)
    /// Any other value, rendered for the message (strings keep their quotes).
    case other(String)

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else if let value = try? container.decode(String.self) {
            self = .other("\"\(value)\"")
        } else if let value = try? container.decode(Double.self) {
            self = .other(String(value))
        } else if let value = try? container.decode(Bool.self) {
            self = .other(String(value))
        } else {
            self = .other("of an unexpected type")
        }
    }
}

/// Envelope shared by every cswap JSON output.
struct Envelope: Decodable {
    let schemaVersion: SchemaVersionValue?
    let error: ErrorPayload?
}

struct ErrorPayload: Decodable {
    let message: String?
}

struct ListPayload: Decodable {
    let accounts: [Account]
}

/// One line of `cswap auto --once --dry-run --json`.
/// The version is checked on the shared `Envelope`, not here.
struct AutoEvent: Decodable {
    let event: String?
    let reason: String?
    let trigger: String?
    let to: AccountRef?
}

public struct AccountRef: Codable, Equatable, Sendable {
    public let number: Int
    public let email: String

    public init(number: Int, email: String) {
        self.number = number
        self.email = email
    }
}

/// Outcome of one dry-run auto-switch tick.
public enum SwitchPreview: Equatable, Sendable {
    case switchTo(AccountRef, trigger: String)
    case noSwitch(reason: String)
    case blocked
}
