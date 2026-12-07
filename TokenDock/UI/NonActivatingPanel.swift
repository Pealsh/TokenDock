import AppKit

/// Never becomes key/main, so it can't steal focus from whatever app the
/// user is in. Used for both the bar and the hover detail.
final class NonActivatingPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// A borderless, non-activating, clear, shadowed panel floating at
    /// status-bar level on every Space.
    static func make(ignoresMouseEvents: Bool) -> NSPanel {
        let panel = NonActivatingPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isOpaque = false
        panel.backgroundColor = .clear
        // System glass surfaces float with a soft shadow.
        panel.hasShadow = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .fullScreenAuxiliary]
        panel.ignoresMouseEvents = ignoresMouseEvents
        panel.isReleasedWhenClosed = false
        // An accessory app is never really "active"; never let AppKit hide
        // the panels on deactivation.
        panel.hidesOnDeactivate = false
        panel.acceptsMouseMovedEvents = true
        return panel
    }
}
