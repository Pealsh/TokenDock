import AppKit
import SwiftUI

/// `NSHostingView` subclass that pops a plain `NSMenu` on right-click. Used
/// because a `.contextMenu` inside a borderless, non-activating panel is
/// unreliable about receiving the gesture.

final class ContextMenuHostingView<Content: View>: NSHostingView<Content> {
    var menuProvider: (() -> NSMenu)?

    /// Drag-to-move the bar (2026-12-07 addition). Both fire with the
    /// current mouse location in screen coordinates. `onDragChanged` fires
    /// repeatedly once the pointer has moved past `DragTracker`'s
    /// threshold from mouse-down; `onDragEnded` fires once on mouse-up,
    /// only if a drag actually started (so a plain click/hover/right-click
    /// is untouched).
    var onDragChanged: ((NSPoint) -> Void)?
    var onDragEnded: ((NSPoint) -> Void)?

    private var dragTracker = DragTracker()

    required init(rootView: Content) {
        super.init(rootView: rootView)
    }

    @available(*, unavailable)
    @MainActor required dynamic init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        menuProvider?()
    }

    override func rightMouseDown(with event: NSEvent) {
        if let menu = menuProvider?() {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        } else {
            super.rightMouseDown(with: event)
        }
    }

    override func mouseDown(with event: NSEvent) {
        dragTracker.begin(at: NSEvent.mouseLocation)
        super.mouseDown(with: event)
    }

    override func mouseDragged(with event: NSEvent) {
        let current = NSEvent.mouseLocation
        if dragTracker.move(to: current) {
            onDragChanged?(current)
        } else {
            super.mouseDragged(with: event)
        }
    }

    override func mouseUp(with event: NSEvent) {
        if dragTracker.isDragging {
            onDragEnded?(NSEvent.mouseLocation)
        } else {
            super.mouseUp(with: event)
        }
        dragTracker = DragTracker()
    }
}
