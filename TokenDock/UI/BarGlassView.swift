import AppKit

/// The bar panel's `contentView`: real Liquid Glass (HIG "regular"
/// material, since the bar carries text) behind the bar's content. No tint
/// (nil = system default) and no extra fill drawn under or over it.
///
/// `NSGlassEffectView.cornerRadius` rounds all 4 corners, but the two on the
/// screen-flush side should look square. So the glass is made `cornerRadius`
/// larger than this view on that side (`DockLayout.glassOverhang`); that part
/// lies outside the window and is never drawn. The content is kept on just
/// the visible part so the rings stay centered in what the user sees.
///
/// (The window itself is deliberately *not* extended past the visible
/// frame: on the top edge that would draw over the menu bar, and on the
/// Dock's edge over the Dock.)
///
/// Being the window's `contentView`, this view is always sized to the
/// window by AppKit, so it re-lays-out the glass on every resize.
final class BarGlassView: NSView {
    private let glassView = NSGlassEffectView()
    private let glassContent = GlassContentView()

    /// The screen edge the bar is flush against.
    var edge: DockEdge = .right {
        didSet {
            if edge != oldValue { layoutGlass() }
        }
    }

    /// The bar's continuous scale (2026-12-07 addition): the
    /// glass's corner radius / screen-edge overhang scales with it.
    var scale: CGFloat = 1.0 {
        didSet {
            if scale != oldValue {
                glassView.cornerRadius = DockMetrics(scale: scale).glassOverhang
                layoutGlass()
            }
        }
    }

    init(content: NSView) {
        super.init(frame: .zero)
        glassView.style = .regular
        glassView.cornerRadius = DockMetrics(scale: scale).glassOverhang
        glassContent.addSubview(content)
        glassView.contentView = glassContent
        addSubview(glassView)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutGlass()
    }

    override func layout() {
        super.layout()
        layoutGlass()
    }

    private func layoutGlass() {
        let layout = DockLayout.glassOverhang(edge: edge, barSize: bounds.size, overhang: glassView.cornerRadius)
        if glassView.frame != layout.glassFrame {
            glassView.frame = layout.glassFrame
        }
        glassContent.contentFrame = layout.contentFrame
    }
}

/// The glass's `contentView`. `NSGlassEffectView` sizes its content view to
/// fill its own bounds, with the content view's origin at the glass's
/// origin, so the glass's coordinates and this view's coordinates are the
/// same. This keeps its single subview (the SwiftUI hosting view) on
/// `contentFrame` whenever either changes, because the glass re-sizes this
/// view to the full (oversized) glass on its own.
private final class GlassContentView: NSView {
    /// The visible part of the glass, in this view's own coordinates
    /// (identical to the glass's coordinates, see above).
    var contentFrame: CGRect = .zero {
        didSet { positionContent() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        positionContent()
    }

    override func layout() {
        super.layout()
        positionContent()
    }

    private func positionContent() {
        guard let content = subviews.first, content.frame != contentFrame else { return }
        content.frame = contentFrame
    }
}
