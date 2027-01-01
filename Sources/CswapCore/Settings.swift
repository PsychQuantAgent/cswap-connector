import Foundation

/// Any JSON value, kept as cswap printed it, so a setting whose type changes in
/// a later cswap release is still passed on instead of failing the whole tool.
public enum JSONValue: Codable, Equatable, Sendable {
    case null
    case bool(Bool)
    /// Kept apart from `number`, because a Double cannot hold every 64-bit integer.
    case integer(Int)
    /// Only for what is too large for `integer`.
    case unsigned(UInt64)
    case number(Double)
    case string(String)
    case array([JSONValue])
    case object([String: JSONValue])

    static let unreadable = JSONValue.string("(unreadable)")

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Int.self) {
            self = .integer(value)
        } else if let value = try? container.decode(UInt64.self) {
            self = .unsigned(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([JSONValue].self) {
            self = .array(value)
        } else if let value = try? container.decode([String: JSONValue].self) {
            self = .object(value)
        } else {
            // A number outside Double's range. It must not fail the whole report.
            self = .unreadable
        }
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case .bool(let value): try container.encode(value)
        case .integer(let value): try container.encode(value)
        case .unsigned(let value): try container.encode(value)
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

    /// The value as a text line shows it.
    var text: String {
        switch self {
        case .null: return "none"
        case .bool(let value): return String(value)
        case .integer(let value): return String(value)
        case .unsigned(let value): return String(value)
        case .number(let value): return String(value)
        case .string(let value): return value
        case .array, .object: return json
        }
    }
}

/// Keeps a setting on one line and still shows what is in it: control characters
/// and line separators are written as `\uXXXX`, above U+FFFF as two of them, as in JSON.
private func singleLine(_ text: String) -> String {
    let breaking = CharacterSet.controlCharacters.union(.newlines)
    return text.unicodeScalars.reduce(into: "") { line, scalar in
        if breaking.contains(scalar) {
            line += String(scalar).utf16.map { String(format: "\\u%04x", $0) }.joined()
        } else {
            line.unicodeScalars.append(scalar)
        }
    }
}

/// One `autoswitch.*` entry of `cswap config list --json`.
public struct SwitchSetting: Equatable, Sendable {
    public let key: String
    public let value: JSONValue
    /// False when cswap reports the default.
    public let isSet: Bool
}

/// The payload also holds the settings file's absolute path and unrecognized
/// keys. They are deliberately not decoded, so they cannot be passed on.
struct ConfigPayload: Decodable {
    static let switchSettingPrefix = "autoswitch."

    let settings: [SwitchSetting]

    init(from decoder: Decoder) throws {
        settings = try decoder.container(keyedBy: CodingKeys.self).decode([Row].self, forKey: .settings).compactMap(\.setting)
    }

    enum CodingKeys: String, CodingKey { case settings }

    /// Reads a row's value only when its key is an `autoswitch.*` key, so no
    /// other row can fail the report.
    struct Row: Decodable {
        let setting: SwitchSetting?

        enum CodingKeys: String, CodingKey { case key, value, isSet }

        init(from decoder: Decoder) throws {
            guard let row = try? decoder.container(keyedBy: CodingKeys.self),
                  let key = try? row.decode(String.self, forKey: .key),
                  key.hasPrefix(ConfigPayload.switchSettingPrefix)
            else {
                setting = nil
                return
            }
            setting = SwitchSetting(
                key: key,
                value: try row.decode(JSONValue.self, forKey: .value),
                isSet: try row.decode(Bool.self, forKey: .isSet)
            )
        }
    }
}

extension Reader {
    // MARK: - cswap config list

    /// The `autoswitch.*` settings in cswap's order.
    public func settings() -> Result<[SwitchSetting], ReaderFailure> {
        payload(.config).flatMap { data in
            guard let payload = try? JSONDecoder().decode(ConfigPayload.self, from: data) else {
                return .failure(.cswapError("output had no settings"))
            }
            return .success(payload.settings)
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
        let lines = [header] + settingLines + ["accounts"] + accounts.map(line(for:)) + [footer]
        return lines.map(singleLine).joined(separator: "\n")
    }

    static func line(for account: Account) -> String {
        var own: [String] = []
        if let threshold = account.threshold { own.append("own threshold \(threshold.text)") }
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
                    "number": .integer($0.number),
                    "email": .string($0.email),
                    "active": .bool($0.active ?? false),
                    "threshold": $0.threshold ?? .null,
                    "disabled": .bool($0.isDisabled),
                ])
            }),
        ]).json
    }
}
