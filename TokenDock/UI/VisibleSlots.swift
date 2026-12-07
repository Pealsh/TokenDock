import Foundation

/// One item actually shown on the bar, in display order: either a gauge
/// ring or a trailing Token tile.
enum VisibleSlotItem: Equatable {
    case gauge(GaugeSlot)
    case month(Provider)
}

/// The single source of truth for "what's on the bar right now" (2026-12-07
/// 切断 addition): `DockBarView` (what it renders) and `DockPanelController`
/// (the panel's length and its hover-index → detail-content mapping) both
/// call this instead of each independently filtering `enabledGauges`/
/// `showClaudeMonth`/`showCodexMonth`/`disabledProviders`, so they can never
/// disagree about the item count or order — in particular, a disconnected
/// provider's gauges and Token tile are excluded from both at once.
@MainActor
enum VisibleSlots {
    /// Enabled gauge slots (in `GaugeID.allCases` order), excluding any
    /// belonging to a disabled provider, then the Claude/Codex Token
    /// tiles that are both turned on and not disabled.
    static func items(
        slots: [GaugeID: GaugeSlot],
        enabledGauges: Set<GaugeID>,
        showClaudeMonth: Bool,
        showCodexMonth: Bool,
        disabledProviders: Set<Provider>
    ) -> [VisibleSlotItem] {
        let gauges = UsageStore.visible(slots, enabled: enabledGauges)
            .filter { !disabledProviders.contains($0.id.provider) }
            .map(VisibleSlotItem.gauge)

        let showClaude = showClaudeMonth && !disabledProviders.contains(.claude)
        let showCodex = showCodexMonth && !disabledProviders.contains(.codex)
        let monthCount = MonthSlots.count(showClaudeMonth: showClaude, showCodexMonth: showCodex)
        let months = (0..<monthCount).compactMap { extraIndex in
            MonthSlots.provider(atExtraIndex: extraIndex, showClaudeMonth: showClaude, showCodexMonth: showCodex)
                .map(VisibleSlotItem.month)
        }

        return gauges + months
    }
}
