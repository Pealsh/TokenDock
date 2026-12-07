import CoreGraphics

/// Pure geometry for placing the dock bar and its detail popovers against a
/// screen edge. Coordinates follow AppKit's convention: origin at the
/// bottom-left, y increasing upward.
enum DockLayout {
    static let thickness: CGFloat = 68
    static let slotLength: CGFloat = 72
    static let spacing: CGFloat = 8
    static let padding: CGFloat = 16
    static let emptyLength: CGFloat = 200
    /// Base glass overhang / corner radius (bar's screen-flush corners).
    static let glassOverhangAmount: CGFloat = 16
    /// Base detail-popover gap from the bar.
    static let detailGap: CGFloat = 8

    /// The bar's length along its long axis for a given number of slots, at
    /// `scale` (continuous 0.6...1.6, 2026-12-07 addition). 0 slots falls back to
    /// `emptyLength` (scaled) so an empty-state message still has room to
    /// render.
    static func length(slotCount: Int, scale: CGFloat = 1.0) -> CGFloat {
        guard slotCount > 0 else { return emptyLength * scale }
        return padding * scale * 2 + CGFloat(slotCount) * slotLength * scale + CGFloat(slotCount - 1) * spacing * scale
    }

    /// The bar's frame, flush against `edge` of `visibleFrame`, or shifted
    /// fully offscreen past that edge when `hidden` is true. `length` is
    /// clamped to the available dimension of `visibleFrame` so the bar never
    /// exceeds the screen. `thickness` scales with `scale`.
    ///
    /// `offset` (2026-12-07 drag-to-move addition) places the bar's center
    /// along its long axis: 0 at the visual start (top for a vertical edge,
    /// left for a horizontal one), 1 at the visual end, 0.5 (the default)
    /// centered — matching the previous, non-draggable behavior exactly.
    /// The result is clamped so the bar always stays fully inside
    /// `visibleFrame` along that axis.
    static func frame(edge: DockEdge, visibleFrame: CGRect, length: CGFloat, hidden: Bool, scale: CGFloat = 1.0, offset: CGFloat = 0.5) -> CGRect {
        let thickness = Self.thickness * scale
        switch edge {
        case .right, .left:
            let clampedLength = min(length, visibleFrame.height)
            let center = visibleFrame.maxY - offset * visibleFrame.height
            let y = min(max(center - clampedLength / 2, visibleFrame.minY), visibleFrame.maxY - clampedLength)
            let x: CGFloat
            if edge == .right {
                x = hidden ? visibleFrame.maxX : visibleFrame.maxX - thickness
            } else {
                x = hidden ? visibleFrame.minX - thickness : visibleFrame.minX
            }
            return CGRect(x: x, y: y, width: thickness, height: clampedLength)

        case .top, .bottom:
            let clampedLength = min(length, visibleFrame.width)
            let center = visibleFrame.minX + offset * visibleFrame.width
            let x = min(max(center - clampedLength / 2, visibleFrame.minX), visibleFrame.maxX - clampedLength)
            let y: CGFloat
            if edge == .top {
                y = hidden ? visibleFrame.maxY : visibleFrame.maxY - thickness
            } else {
                y = hidden ? visibleFrame.minY - thickness : visibleFrame.minY
            }
            return CGRect(x: x, y: y, width: clampedLength, height: thickness)
        }
    }

    /// The 0...1 fraction (see `frame`'s `offset`) corresponding to
    /// `location` along `edge`'s long axis within `visibleFrame`, clamped
    /// to `0...1`. Used to turn a drag's current mouse location into the
    /// bar's new `offset` while dragging and on drop.
    static func offsetFraction(edge: DockEdge, location: CGPoint, visibleFrame: CGRect) -> CGFloat {
        let fraction: CGFloat
        switch edge {
        case .right, .left:
            guard visibleFrame.height > 0 else { return 0.5 }
            fraction = (visibleFrame.maxY - location.y) / visibleFrame.height
        case .top, .bottom:
            guard visibleFrame.width > 0 else { return 0.5 }
            fraction = (location.x - visibleFrame.minX) / visibleFrame.width
        }
        return min(max(fraction, 0), 1)
    }

    /// Distance from `location` to `edge` of `screenFrame` (not
    /// `visibleFrame`: the drag-to-snap decision below cares about the
    /// physical screen edge, same as `hotZone`).
    static func distance(toEdge edge: DockEdge, location: CGPoint, screenFrame: CGRect) -> CGFloat {
        switch edge {
        case .right: return screenFrame.maxX - location.x
        case .left: return location.x - screenFrame.minX
        case .top: return screenFrame.maxY - location.y
        case .bottom: return location.y - screenFrame.minY
        }
    }

    /// Whether a drag release at `location` should move the bar to a
    /// different edge: the closest *other* edge, but only if it's both
    /// within `threshold` (80pt) of the pointer and strictly closer than
    /// the current edge. Otherwise the bar stays on `current`. Pure
    /// decision function so it can be unit tested without AppKit.
    static func snapEdge(current: DockEdge, location: CGPoint, screenFrame: CGRect, threshold: CGFloat = 80) -> DockEdge {
        let currentDistance = distance(toEdge: current, location: location, screenFrame: screenFrame)
        var best = current
        var bestDistance = currentDistance
        for edge in DockEdge.allCases where edge != current {
            let candidateDistance = distance(toEdge: edge, location: location, screenFrame: screenFrame)
            if candidateDistance <= threshold && candidateDistance < bestDistance {
                best = edge
                bestDistance = candidateDistance
            }
        }
        return best
    }

    /// A 4pt strip along `edge` of the full `screenFrame`, used to detect
    /// mouse presence that should reveal an auto-hidden bar.
    static func hotZone(edge: DockEdge, screenFrame: CGRect) -> CGRect {
        let hotZoneThickness: CGFloat = 4
        switch edge {
        case .right:
            return CGRect(x: screenFrame.maxX - hotZoneThickness, y: screenFrame.minY, width: hotZoneThickness, height: screenFrame.height)
        case .left:
            return CGRect(x: screenFrame.minX, y: screenFrame.minY, width: hotZoneThickness, height: screenFrame.height)
        case .top:
            return CGRect(x: screenFrame.minX, y: screenFrame.maxY - hotZoneThickness, width: screenFrame.width, height: hotZoneThickness)
        case .bottom:
            return CGRect(x: screenFrame.minX, y: screenFrame.minY, width: screenFrame.width, height: hotZoneThickness)
        }
    }

    /// The frame for a slot's detail popover: placed 8pt from the bar on its
    /// inner side, centered on that slot's position along the bar's long
    /// axis. Slot 0 is the visual start of the bar (top for vertical bars,
    /// left for horizontal bars).
    static func detailFrame(edge: DockEdge, barFrame: CGRect, slotIndex: Int, size: CGSize, scale: CGFloat = 1.0) -> CGRect {
        let gap: CGFloat = detailGap * scale
        let scaledPadding = padding * scale
        let scaledSlotLength = slotLength * scale
        let scaledSpacing = spacing * scale
        let offset = CGFloat(slotIndex) * (scaledSlotLength + scaledSpacing)

        switch edge {
        case .right, .left:
            let centerY = barFrame.maxY - scaledPadding - scaledSlotLength / 2 - offset
            let y = centerY - size.height / 2
            let x = edge == .right ? barFrame.minX - gap - size.width : barFrame.maxX + gap
            return CGRect(x: x, y: y, width: size.width, height: size.height)

        case .top, .bottom:
            let centerX = barFrame.minX + scaledPadding + scaledSlotLength / 2 + offset
            let x = centerX - size.width / 2
            let y = edge == .top ? barFrame.minY - gap - size.height : barFrame.maxY + gap
            return CGRect(x: x, y: y, width: size.width, height: size.height)
        }
    }

    /// Where to put the bar's glass and its content inside a bar window of
    /// `barSize`. The glass rounds all 4 corners uniformly, so it is made
    /// `overhang` larger on the screen-flush side: that part (with its two
    /// rounded corners) lies outside the window's bounds and is never drawn,
    /// leaving those corners looking square. `glassFrame` is in the bar
    /// window's coordinates; `contentFrame` is in the glass's own
    /// coordinates and covers exactly the visible part of the glass, so the
    /// rings stay centered in what the user actually sees.
    static func glassOverhang(edge: DockEdge, barSize: CGSize, overhang: CGFloat) -> (glassFrame: CGRect, contentFrame: CGRect) {
        let w = barSize.width
        let h = barSize.height
        switch edge {
        case .right:
            return (CGRect(x: 0, y: 0, width: w + overhang, height: h),
                    CGRect(x: 0, y: 0, width: w, height: h))
        case .left:
            return (CGRect(x: -overhang, y: 0, width: w + overhang, height: h),
                    CGRect(x: overhang, y: 0, width: w, height: h))
        case .top:
            return (CGRect(x: 0, y: 0, width: w, height: h + overhang),
                    CGRect(x: 0, y: 0, width: w, height: h))
        case .bottom:
            return (CGRect(x: 0, y: -overhang, width: w, height: h + overhang),
                    CGRect(x: 0, y: overhang, width: w, height: h))
        }
    }
}

/// Convenience bundle of `DockLayout`'s base constants pre-multiplied by
/// `scale` (2026-12-07 size addition), for call sites that need several of
/// them at once (glass views, detail panel) instead of repeating `* scale`.
struct DockMetrics {
    let scale: CGFloat

    init(scale: CGFloat) {
        self.scale = scale
    }

    var thickness: CGFloat { DockLayout.thickness * scale }
    var slotLength: CGFloat { DockLayout.slotLength * scale }
    var spacing: CGFloat { DockLayout.spacing * scale }
    var padding: CGFloat { DockLayout.padding * scale }
    var emptyLength: CGFloat { DockLayout.emptyLength * scale }
    /// The bar glass's corner radius / screen-edge overhang.
    var glassOverhang: CGFloat { DockLayout.glassOverhangAmount * scale }
    /// The detail popover's corner radius.
    var detailCornerRadius: CGFloat { 14 * scale }

    static let `default` = DockMetrics(scale: 1.0)
}
