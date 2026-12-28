import Foundation

/// One request to Claude, without any of its content.
package struct LoggedRequest: Equatable, Sendable {
    /// A hash of the message id. Resumed and forked sessions copy records, so an id can occur in several files.
    package let id: UInt64
    /// Seconds since 1970. The time of the record before the answer, which is when the request was sent.
    package let sent: Double
    /// When the answer was logged.
    package let logged: Double
    package let units: Double
}

/// Reads one of Claude Code's session logs from a given offset on: requests, or errors.
///
/// Only assistant records with token counts are decoded, and of those only the id, the model,
/// the time and the counts. Of every other record, only the time is looked at.
/// For limit errors, only records that Claude Code wrote for an API error are decoded.
package final class SessionLogReader {
    package struct Position: Equatable, Sendable {
        /// Up to where complete lines were read.
        var offset: Int64 = 0
        /// The time of the last record before `offset`.
        var lastTime = 0.0

        package init(offset: Int64 = 0) { self.offset = offset }
    }

    package init() {}

    /// An answer later than this after the record before it was not a reply to that record.
    static let longestAnswer = 15.0 * 60
    private static let chunk = 4 << 20
    /// No request record is this long. A longer line is skipped, so that memory stays bounded.
    private static let longestLine = 64 << 20
    /// Kept between files, because there can be a thousand of them.
    private var buffer = [UInt8](repeating: 0, count: chunk)

    private struct Record: Decodable {
        struct Message: Decodable {
            let id: String?
            let model: String?
            let usage: TokenCounts?
        }
        let type: String?
        let message: Message?
    }

    /// Reads to the end of the file, or until `stop` returns true, and passes on requests sent after `since`.
    package func read(
        _ file: Int32, from position: Position, since: Double, stop: () -> Bool = { false }, _ body: (LoggedRequest) -> Void
    ) -> Position {
        var lastTime = position.lastTime
        var next = SessionLogReader.Position(offset: lines(file, from: position.offset, stop: stop) { Self.request($0, &lastTime, since, body) })
        next.lastTime = lastTime
        return next
    }

    private struct ErrorRecord: Decodable {
        struct Message: Decodable { let content: [Content] }
        struct Content: Decodable { let text: String? }
        let isApiErrorMessage: Bool
        let error: String
        let apiErrorStatus: Int
        let timestamp: String
        let message: Message
    }

    /// Passes on the text and the time of each record of a rate-limit error, and returns up to where it read.
    /// The same words in a conversation are not such a record.
    func readLimitErrors(_ file: Int32, from offset: Int64, _ body: (String, Date) -> Void) -> Int64 {
        lines(file, from: offset) { bytes in
            guard Self.find(Self.apiError, in: bytes) != nil, let record = try? JSONDecoder().decode(ErrorRecord.self, from: Data(bytes)),
                  record.isApiErrorMessage, record.error == "rate_limit", record.apiErrorStatus == 429,
                  let logged = AccountsBlock.parseDate(record.timestamp) else { return }
            for text in record.message.content.compactMap(\.text) { body(text, logged) }
        }
    }

    /// Calls `body` with each complete line, and returns up to where it read.
    private func lines(_ file: Int32, from offset: Int64, stop: () -> Bool = { false }, _ body: (UnsafeRawBufferPointer) -> Void) -> Int64 {
        var offset = offset
        var filled = 0
        var skipping = false
        while !stop() {
            if filled == buffer.count {
                if buffer.count < Self.longestLine {
                    buffer.append(contentsOf: [UInt8](repeating: 0, count: buffer.count))
                } else {
                    offset += Int64(filled)
                    filled = 0
                    skipping = true
                }
            }
            let count = buffer.withUnsafeMutableBytes { bytes in
                pread(file, bytes.baseAddress! + filled, bytes.count - filled, off_t(offset) + off_t(filled))
            }
            guard count > 0 else { break }
            filled += count

            var start = 0
            buffer.withUnsafeBytes { bytes in
                while let newline = memchr(bytes.baseAddress! + start, 10, filled - start) {
                    let end = bytes.baseAddress!.distance(to: UnsafeRawPointer(newline))
                    if skipping {
                        skipping = false
                    } else {
                        body(UnsafeRawBufferPointer(rebasing: bytes[start..<end]))
                    }
                    start = end + 1
                }
                if start > 0, start < filled {
                    memmove(UnsafeMutableRawPointer(mutating: bytes.baseAddress!), bytes.baseAddress! + start, filled - start)
                }
            }
            offset += Int64(start)
            filled -= start
        }
        return offset
    }

    private static func request(
        _ bytes: UnsafeRawBufferPointer, _ lastTime: inout Double, _ since: Double, _ body: (LoggedRequest) -> Void
    ) {
        guard let time = time(in: bytes) else { return }
        defer { lastTime = time }
        guard time > since, find(assistant, in: bytes) != nil, find(usage, in: bytes) != nil,
              let record = try? JSONDecoder().decode(Record.self, from: Data(bytes)), record.type == "assistant",
              let message = record.message, let model = message.model, let tokens = message.usage,
              let units = TokenUnits.units(model: model, tokens), units > 0
        else { return }
        let sent = lastTime <= time && time - lastTime <= longestAnswer ? lastTime : time
        body(LoggedRequest(id: hash(message.id ?? "\(time)"), sent: sent, logged: time, units: units))
    }

    /// An offset before the first record later than `time`. The records of a file are in order of time.
    package static func offset(in file: Int32, size: Int64, of time: Double) -> Int64 {
        var low: Int64 = 0, high = size
        var buffer = [UInt8](repeating: 0, count: 256 << 10)
        while high - low > Int64(chunk) {
            let middle = low + (high - low) / 2
            let count = buffer.withUnsafeMutableBytes { pread(file, $0.baseAddress!, $0.count, off_t(middle)) }
            let found = buffer.withUnsafeBytes { bytes -> Double? in
                guard count > 0, let newline = memchr(bytes.baseAddress!, 10, count) else { return nil }
                let start = bytes.baseAddress!.distance(to: UnsafeRawPointer(newline))
                return self.time(in: UnsafeRawBufferPointer(rebasing: bytes[start..<count]))
            }
            // Without a time there, search the earlier half: that reads more, but misses nothing.
            // `found` is without its fraction of a second.
            if let found, found + 1 <= time { low = middle } else { high = middle }
        }
        return low
    }

    // MARK: - Bytes

    private static let assistant = Array(#""type":"assistant""#.utf8)
    private static let usage = Array(#""usage":{"#.utf8)
    private static let apiError = Array(#""isApiErrorMessage":true"#.utf8)
    private static let timestamp = Array(#""timestamp":""#.utf8)

    private static func find(_ needle: [UInt8], in bytes: UnsafeRawBufferPointer) -> Int? {
        guard let base = bytes.baseAddress, let found = memmem(base, bytes.count, needle, needle.count) else { return nil }
        return base.distance(to: UnsafeRawPointer(found))
    }

    /// The first `timestamp` of a record, such as 2026-01-31T06:00:00.123Z, as seconds since 1970.
    private static func time(in bytes: UnsafeRawBufferPointer) -> Double? {
        guard let found = find(timestamp, in: bytes) else { return nil }
        let start = found + timestamp.count
        guard bytes.count >= start + 20 else { return nil }
        func number(_ from: Int, _ length: Int) -> Int? {
            var value = 0
            for byte in bytes[(start + from)..<(start + from + length)] {
                guard byte >= 48, byte <= 57 else { return nil }
                value = value * 10 + Int(byte - 48)
            }
            return value
        }
        guard let year = number(0, 4), let month = number(5, 2), let day = number(8, 2),
              let hour = number(11, 2), let minute = number(14, 2), let second = number(17, 2)
        else { return nil }
        // Days since 1970 in the Gregorian calendar, counting years from March.
        let y = month <= 2 ? year - 1 : year, m = (month + 9) % 12
        let days = 365 * y + y / 4 - y / 100 + y / 400 + (153 * m + 2) / 5 + day - 1 - 719_468
        return Double(days * 86400 + hour * 3600 + minute * 60 + second)
    }

    /// FNV-1a.
    static func hash(_ text: String) -> UInt64 {
        text.utf8.reduce(14_695_981_039_346_656_037) { ($0 ^ UInt64($1)) &* 1_099_511_628_211 }
    }
}
