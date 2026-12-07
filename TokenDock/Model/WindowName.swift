import Foundation

/// Pure mapping from a rate-limit window's length to a short display label.
/// Claude's two windows are always 5h / Week; Codex's windows vary by plan
/// and are reported by the API (`limit_window_seconds`) or the session log
/// (`window_minutes * 60`), so the label is derived from the data rather
/// than hard-coded per gauge.
enum WindowName {
    static func label(seconds: TimeInterval) -> String {
        let whole = Int(seconds.rounded())
        switch whole {
        case 18_000: return "5h"
        case 604_800: return "Week"
        case 2_592_000: return "30d"
        default:
            if whole > 0, whole % 86_400 == 0 {
                return "\(whole / 86_400)d"
            }
            if whole < 3_600 {
                let minutes = max(whole, 0) / 60
                return whole > 0 && minutes == 0 ? "1m" : "\(minutes)m"
            }
            return "\(max(whole, 0) / 3_600)h"
        }
    }
}
