import Foundation

/// Codex token usage for a time window (currently: the current calendar
/// month). Unlike `TokenCount`, `total` is a stored value taken directly
/// from the log's `total_tokens` field (input + output, roughly) rather
/// than a sum of the other fields: `cached` is a subset of `input` in the
/// Codex log, not an additional category, so summing it in would
/// double-count.
struct CodexTokenCount: Equatable {
    var input = 0
    var cached = 0
    var output = 0
    var total = 0

    static func + (l: CodexTokenCount, r: CodexTokenCount) -> CodexTokenCount {
        CodexTokenCount(input: l.input + r.input, cached: l.cached + r.cached, output: l.output + r.output, total: l.total + r.total)
    }

    static func - (l: CodexTokenCount, r: CodexTokenCount) -> CodexTokenCount {
        CodexTokenCount(input: l.input - r.input, cached: l.cached - r.cached, output: l.output - r.output, total: l.total - r.total)
    }

    /// Every field floored at zero.
    var clampedAtZero: CodexTokenCount {
        CodexTokenCount(input: max(0, input), cached: max(0, cached), output: max(0, output), total: max(0, total))
    }
}

/// This month's Codex token usage, plus when it was last scanned.
struct CodexMonthlyUsage: Equatable {
    let tokens: CodexTokenCount
    let updatedAt: Date
}
