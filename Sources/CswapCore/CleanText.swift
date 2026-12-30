import Foundation

/// Names of accounts go into terminals and into what Claude reads. A control character or a line break in one
/// could begin a line of its own there, so none comes in.
enum CleanText {
    /// The same JSON, with one space for each run of such characters in its texts. What is no JSON stays as it is.
    static func json(_ data: Data) -> Data {
        guard let value = try? JSONSerialization.jsonObject(with: data) else { return data }
        return (try? JSONSerialization.data(withJSONObject: clean(value))) ?? data
    }

    private static func clean(_ value: Any) -> Any {
        switch value {
        case let text as String: line(text)
        case let list as [Any]: list.map(clean)
        case let object as [String: Any]: object.mapValues(clean)
        default: value
        }
    }

    static func line(_ text: String) -> String {
        text.unicodeScalars.split {
            [.control, .lineSeparator, .paragraphSeparator].contains($0.properties.generalCategory) || $0.properties.isBidiControl
        }.map { String(Substring($0)) }.joined(separator: " ")
    }
}
