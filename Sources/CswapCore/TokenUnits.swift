import Foundation

/// The token counts of one request, as Claude Code logs them.
struct TokenCounts: Decodable, Equatable {
    struct CacheCreation: Decodable, Equatable {
        let ephemeral_1h_input_tokens: Int?
    }
    let input_tokens: Int?
    let output_tokens: Int?
    let cache_read_input_tokens: Int?
    let cache_creation_input_tokens: Int?
    let cache_creation: CacheCreation?
    let speed: String?
}

/// Weighs token kinds and models into one unit: the API price in US dollars.
///
/// How a subscription weighs them is not published, so this is a stand-in. Only the ratios matter,
/// because the units per 1% are measured.
enum TokenUnits {
    struct Price: Equatable {
        /// Per million tokens.
        let input, output, cacheRead: Double
        /// Of the input price.
        static let fiveMinuteWrite = 1.25
        static let oneHourWrite = 2.0
    }

    /// From https://platform.claude.com/docs/en/about-claude/pricing on 2026-12-28, the longest matching name first.
    private static let prices: [(name: String, price: Price)] = [
        ("fable-5-2", Price(input: 8, output: 40, cacheRead: 0.2)),
        ("fable-5-1", Price(input: 10, output: 50, cacheRead: 0.25)),
        ("fable", Price(input: 10, output: 50, cacheRead: 1)),
        ("opus-5-6", Price(input: 4, output: 20, cacheRead: 0.2)),
        ("opus-5-5", Price(input: 4, output: 20, cacheRead: 0.2)),
        ("opus", Price(input: 5, output: 25, cacheRead: 0.5)),
        ("sonnet-5-6", Price(input: 2, output: 10, cacheRead: 0.1)),
        ("sonnet-5-5", Price(input: 2, output: 10, cacheRead: 0.1)),
        ("sonnet-5", Price(input: 2, output: 10, cacheRead: 0.2)),
        ("sonnet", Price(input: 3, output: 15, cacheRead: 0.3)),
        ("haiku-5-5", Price(input: 0.1, output: 0.5, cacheRead: 0.01)),
        ("haiku", Price(input: 1, output: 5, cacheRead: 0.1)),
    ]
    /// For a model that is not in the list yet.
    private static let newest = Price(input: 4, output: 20, cacheRead: 0.2)
    /// Haiku 5.5 costs five times as much when the prompt is longer than this.
    private static let longPrompt = 100_000.0

    static func price(of model: String) -> Price {
        prices.first { model.contains($0.name) }?.price ?? newest
    }

    /// nil for what does not use up a subscription's windows.
    static func units(model: String, _ tokens: TokenCounts) -> Double? {
        // Claude Code's own messages, and fast mode, which is paid from usage credits.
        guard model != "<synthetic>", tokens.speed != "fast" else { return nil }
        let price = price(of: model)
        let written = Double(tokens.cache_creation_input_tokens ?? 0)
        let oneHour = min(Double(tokens.cache_creation?.ephemeral_1h_input_tokens ?? 0), written)
        let input = Double(tokens.input_tokens ?? 0), read = Double(tokens.cache_read_input_tokens ?? 0)
        let cost = (input + (written - oneHour) * Price.fiveMinuteWrite + oneHour * Price.oneHourWrite) * price.input
            + read * price.cacheRead + Double(tokens.output_tokens ?? 0) * price.output
        let factor = model.contains("haiku-5-5") && input + read + written > longPrompt ? 5.0 : 1
        return cost * factor / 1_000_000
    }
}
