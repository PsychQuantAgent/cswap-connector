import Foundation

/// Any JSON value, kept as cswap printed it, so a setting whose type changes in
/// a later cswap release is still passed on instead of failing the whole tool.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else {
            self = .object(try container.decode([String: JSONValue].self))
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .number(let value): try container.encode(value)
        case .string(let value): try container.encode(value)
        case .array(let value): try container.encode(value)
        case .object(let value): try container.encode(value)
        }
    }

    /// Compact JSON with sorted keys.
    var json: String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        guard let data = try? encoder.encode(self) else { return "null" }
        return String(decoding: data, as: UTF8.self)
    }

    /// The value as one text line shows it.
    var text: String {
        switch self {
        case .null: return "none"
        case .bool(let value): return String(value)
        // `Int(value)` would trap on a number outside Int's range.
        case .number(let value): return Int(exactly: value).map(String.init) ?? String(value)
        case .string(let value): return value
        case .array, .object: return json
        }
    }
}

/// One `autoswitch.*` entry of `cswap config list --json`.
public struct SwitchSetting: Decodable, Equatable, Sendable {
    public let key: String
    public let value: JSONValue
    /// False when cswap reports the default.
    public let isSet: Bool
}

/// The payload also holds the settings file's absolute path and unrecognized
/// keys. They are deliberately not decoded, so they cannot be passed on.
struct ConfigPayload: Decodable {
    let settings: [SwitchSetting]
}

extension Reader {
    static let switchSettingPrefix = "autoswitch."

    // MARK: - cswap config list

    /// The `autoswitch.*` settings in cswap's order.
    public func settings() -> Result<[SwitchSetting], ReaderFailure> {
        payload(Self.configArguments).flatMap { data in
            guard let payload = try? JSONDecoder().decode(ConfigPayload.self, from: data) else {
                return .failure(.cswapError("output had no settings"))
            }
            return .success(payload.settings.filter { $0.key.hasPrefix(Self.switchSettingPrefix) })
        }
    }
}

/// Renders the two content items of the `cswap_settings` tool. Values are shown
/// as cswap reports them; which switch line applies to an account is cswap's
/// decision and is not computed here.
public enum SettingsBlock {
    public static let header = "cswap switch settings"
    public static let footer = "cswap does not report whether auto-switch is running."

    public static func render(_ settings: [SwitchSetting], accounts: [Account]) -> String {
        let settingLines = settings.map { "\($0.key): \($0.value.text) (\($0.isSet ? "set" : "default"))" }
        return ([header] + settingLines + ["accounts"] + accounts.map(line(for:)) + [footer]).joined(separator: "\n")
    }

    static func line(for account: Account) -> String {
        var own: [String] = []
        if let threshold = account.threshold { own.append("own threshold \(JSONValue.number(threshold).text)") }
        if account.isDisabled { own.append("disabled") }
        if own.isEmpty { own.append("no settings of its own") }
        return ([account.heading] + own).joined(separator: " · ")
    }

    static func json(_ settings: [SwitchSetting], accounts: [Account]) -> String {
        JSONValue.object([
            "settings": .array(settings.map {
                .object(["key": .string($0.key), "value": $0.value, "isSet": .bool($0.isSet)])
            }),
            "accounts": .array(accounts.map {
                .object([
                    "number": .number(Double($0.number)),
                    "email": .string($0.email),
                    "active": .bool($0.active ?? false),
                    "threshold": $0.threshold.map(JSONValue.number) ?? .null,
                    "disabled": .bool($0.isDisabled),
                ])
            }),
        ]).json
    }
}
