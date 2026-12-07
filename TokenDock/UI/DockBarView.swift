import SwiftUI

/// The dock-style bar: a row (horizontal edges) or column (vertical edges)
/// of `RingView`s. Purely transparent SwiftUI content — the Liquid Glass
/// background lives at the AppKit level (`NSGlassEffectView`, see
/// `DockPanelController`), not here. Right-click handling also lives at
/// the AppKit level.
struct DockBarView: View {
    @ObservedObject var store: UsageStore
    @ObservedObject var settings: AppSettings
    var onHover: (Int?) -> Void
    /// Hands the SwiftUI `Settings` scene's `OpenSettingsAction` out to
    /// AppKit (`DockPanelController`) once, on first appear — there's no
    /// way to read it from outside a `View`'s environment, and the menu's
    /// "設定…" item is built and invoked from AppKit code.
    var onSettingsActionAvailable: ((OpenSettingsAction) -> Void)?

    @Environment(\.openSettings) private var openSettingsAction

    @State private var hoveredIndex: Int?

    /// What's actually on the bar right now, in display order — the same
    /// list `DockPanelController` uses for the panel's length and its
    /// hover-index → detail mapping, so the two can never disagree (see
    /// `VisibleSlots`).
    private var items: [VisibleSlotItem] {
        VisibleSlots.items(
            slots: store.slots,
            enabledGauges: settings.enabledGauges,
            showClaudeMonth: settings.showClaudeMonth,
            showCodexMonth: settings.showCodexMonth,
            disabledProviders: settings.disabledProviders
        )
    }

    private var isVertical: Bool {
        settings.edge == .left || settings.edge == .right
    }

    private var scale: CGFloat { settings.scale }
    private var metrics: DockMetrics { DockMetrics(scale: scale) }

    var body: some View {
        content
            .fontDesign(.rounded)
            .onAppear { onSettingsActionAvailable?(openSettingsAction) }
    }

    @ViewBuilder
    private var content: some View {
        let items = self.items
        if items.isEmpty {
            emptyMessage
        } else if isVertical {
            VStack(spacing: metrics.spacing) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    cell(for: item, index: index)
                        .frame(height: metrics.slotLength)
                }
            }
            .padding(.vertical, metrics.padding)
        } else {
            HStack(spacing: metrics.spacing) {
                ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                    cell(for: item, index: index)
                        .frame(width: metrics.slotLength)
                }
            }
            .padding(.horizontal, metrics.padding)
        }
    }

    @ViewBuilder
    private func cell(for item: VisibleSlotItem, index: Int) -> some View {
        switch item {
        case .gauge(let slot):
            ringCell(slot: slot, index: index)
        case .month(let provider):
            monthCell(provider: provider, index: index)
        }
    }

    /// Hover feedback on the bar itself is just the ring's own 1.08 scale
    /// (see `RingView`) plus the detail panel; no background highlight.
    private func ringCell(slot: GaugeSlot, index: Int) -> some View {
        RingView(slot: slot, now: store.now, isHovered: hoveredIndex == index, scale: scale)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    hoveredIndex = index
                    onHover(index)
                } else if hoveredIndex == index {
                    hoveredIndex = nil
                    onHover(nil)
                }
            }
            .animation(.easeOut(duration: 0.15), value: hoveredIndex)
    }

    /// A month-tokens tile, appended after the gauge slots.
    private func monthCell(provider: Provider, index: Int) -> some View {
        MonthTileView(
            provider: provider,
            total: provider == .claude ? store.claudeMonthly?.tokens.total : store.codexMonthly?.tokens.total,
            scale: scale
        )
            .contentShape(Rectangle())
            .onHover { hovering in
                if hovering {
                    hoveredIndex = index
                    onHover(index)
                } else if hoveredIndex == index {
                    hoveredIndex = nil
                    onHover(nil)
                }
            }
            .animation(.easeOut(duration: 0.15), value: hoveredIndex)
    }

    private var emptyMessage: some View {
        Text(settings.language.text("表示するゲージがありません（右クリックで設定）"))
            .font(.system(size: 10))
            .foregroundColor(.secondary)
            .multilineTextAlignment(.center)
            .frame(width: isVertical ? metrics.thickness - 16 * scale : metrics.emptyLength - 24 * scale)
            .padding(12)
    }
}
