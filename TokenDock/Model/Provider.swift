import Foundation

/// The two services TokenDock watches. Used everywhere a gauge, month
/// tile, connection line or login action needs to know which one it's
/// about, instead of comparing display strings.
enum Provider: String, CaseIterable, Equatable, Sendable {
    case claude
    case codex

    /// "Claude" / "Codex", as shown in the UI.
    var displayName: String {
        switch self {
        case .claude: return "Claude"
        case .codex: return "Codex"
        }
    }
}
