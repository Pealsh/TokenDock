import Foundation

/// Pure slot math for the trailing month-tokens tiles (Claude, then Codex),
/// shared by `DockBarView` (which slot to render which tile in) and
/// `DockPanelController` (which slot index maps to which tile's detail).
enum MonthSlots {
    static func count(showClaudeMonth: Bool, showCodexMonth: Bool) -> Int {
        (showClaudeMonth ? 1 : 0) + (showCodexMonth ? 1 : 0)
    }

    /// The provider at `extraIndex`, a 0-based index
    /// counted from the first tile after the gauge slots. `nil` if that
    /// index is out of range for the enabled tiles.
    static func provider(atExtraIndex extraIndex: Int, showClaudeMonth: Bool, showCodexMonth: Bool) -> Provider? {
        var remaining = extraIndex
        if showClaudeMonth {
            if remaining == 0 { return .claude }
            remaining -= 1
        }
        if showCodexMonth, remaining == 0 { return .codex }
        return nil
    }
}
