import Foundation

/// Claude Code token usage for a time window (currently: the current
/// calendar month). Mirrors the four counters in a log line's
/// `message.usage`.
struct TokenCount: Equatable {
    var input = 0
    var output = 0
    var cacheCreation = 0
    var cacheRead = 0

    var total: Int { input + output + cacheCreation + cacheRead }

    static func + (l: TokenCount, r: TokenCount) -> TokenCount {
        TokenCount(
            input: l.input + r.input,
            output: l.output + r.output,
            cacheCreation: l.cacheCreation + r.cacheCreation,
            cacheRead: l.cacheRead + r.cacheRead
        )
    }
}

/// Compact human-readable formatting for large token counts: "950",
/// "1.2K", "12.3M", "3.4B" — one decimal digit, rounded to nearest.
enum TokenFormatter {
    // Largest tier first, so a value that rounds up into the next tier
    // (e.g. 999_999 -> 1000.0K) can fall through to it.
    private static let tiers: [(divisor: Double, suffix: String)] = [
        (1_000_000_000, "B"),
        (1_000_000, "M"),
        (1_000, "K")
    ]

    static func compact(_ n: Int) -> String {
        guard n >= 1_000 else { return "\(n)" }

        for (index, tier) in tiers.enumerated() {
            guard Double(n) >= tier.divisor else { continue }

            let rounded = round(Double(n) / tier.divisor, places: 1)
            if rounded >= 1_000, index > 0 {
                let biggerTier = tiers[index - 1]
                return format(round(Double(n) / biggerTier.divisor, places: 1), suffix: biggerTier.suffix)
            }
            return format(rounded, suffix: tier.suffix)
        }
        return "\(n)"
    }

    private static func round(_ value: Double, places: Int) -> Double {
        let factor = pow(10, Double(places))
        return (value * factor).rounded() / factor
    }

    private static func format(_ value: Double, suffix: String) -> String {
        String(format: "%.1f%@", value, suffix)
    }
}
