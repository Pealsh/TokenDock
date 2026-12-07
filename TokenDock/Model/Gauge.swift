import Foundation

enum GaugeID: String, CaseIterable, Codable {
    case claude5h
    case claudeWeek
    case codexPrimary
    case codexSecondary
}

extension GaugeID {
    var title: String {
        switch self {
        case .claude5h: return "Claude 5時間枠"
        case .claudeWeek: return "Claude 週枠"
        case .codexPrimary: return "Codex 主枠"
        case .codexSecondary: return "Codex 副枠"
        }
    }

    var label: String {
        switch self {
        case .claude5h: return "5h"
        case .claudeWeek: return "Week"
        case .codexPrimary: return "CX"
        case .codexSecondary: return "CX2"
        }
    }

    /// The service this gauge belongs to (its `displayName` is the ring's
    /// / detail title's first line).
    var provider: Provider {
        switch self {
        case .claude5h, .claudeWeek: return .claude
        case .codexPrimary, .codexSecondary: return .codex
        }
    }

    /// Claude's windows are a fixed length regardless of data. Codex's
    /// windows vary by plan, so there is no fixed value: the length comes
    /// from the gauge itself (`Gauge.windowSeconds`, set by the reader).
    var fixedWindowSeconds: TimeInterval? {
        switch self {
        case .claude5h: return 18_000
        case .claudeWeek: return 604_800
        case .codexPrimary, .codexSecondary: return nil
        }
    }
}

struct Gauge: Equatable {
    let id: GaugeID
    let usedPercent: Double
    let resetsAt: Date
    let updatedAt: Date
    /// The rate-limit window's length, when known from the data (Claude's
    /// API response, Codex's API `limit_window_seconds`, or Codex's log
    /// `window_minutes * 60`). `nil` falls back to `id.fixedWindowSeconds`.
    let windowSeconds: TimeInterval?

    init(id: GaugeID, usedPercent: Double, resetsAt: Date, updatedAt: Date, windowSeconds: TimeInterval? = nil) {
        self.id = id
        self.usedPercent = usedPercent
        self.resetsAt = resetsAt
        self.updatedAt = updatedAt
        self.windowSeconds = windowSeconds
    }

    func remainingPercent(now: Date) -> Double {
        if now >= resetsAt {
            return 100
        }
        return min(max(100 - usedPercent, 0), 100)
    }
}

enum ReadResult: Equatable {
    case gauges([Gauge])
    case missing(String)
    case corrupt
}
