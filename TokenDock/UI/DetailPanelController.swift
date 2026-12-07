import AppKit
import SwiftUI

/// The hover detail popover: a non-interactive glass panel next to the
/// hovered slot. Split out of `DockPanelController`, which decides what
/// to show; this owns the panel and remembers which slot it's showing.
@MainActor
final class DetailPanelController {
    let panel: NSPanel
    private let hostingView: NSHostingView<DetailContainerView>
    private let glassView = NSGlassEffectView()

    /// The slot the detail is showing, or `nil` when it's closed.
    private(set) var hoveredIndex: Int?

    init() {
        panel = NonActivatingPanel.make(ignoresMouseEvents: true)
        hostingView = NSHostingView(rootView: DetailContainerView(content: .gauge(GaugeSlot(id: .claude5h, gauge: nil, message: nil)), now: Date()))

        glassView.style = .regular
        glassView.cornerRadius = DockMetrics.default.detailCornerRadius
        glassView.contentView = hostingView
        panel.contentView = glassView
    }

    /// Shows `content` next to slot `index` of a bar at `barFrame`, at the
    /// given `scale` (the bar's scale, 2026-12-07 addition): the panel's
    /// corner radius and its position relative to the bar both scale.
    func show(_ content: DetailContent, now: Date, slotIndex index: Int, edge: DockEdge, barFrame: CGRect, scale: CGFloat = 1.0, language: AppLanguage) {
        hoveredIndex = index
        hostingView.rootView = DetailContainerView(content: content, now: now, language: language)
        glassView.cornerRadius = DockMetrics(scale: scale).detailCornerRadius

        let size = hostingView.fittingSize
        let frame = DockLayout.detailFrame(edge: edge, barFrame: barFrame, slotIndex: index, size: size, scale: scale)
        panel.setFrame(frame, display: true)
        hostingView.frame = CGRect(origin: .zero, size: size)
        panel.invalidateShadow()
        panel.orderFrontRegardless()
    }

    func dismiss() {
        hoveredIndex = nil
        panel.orderOut(nil)
    }
}
