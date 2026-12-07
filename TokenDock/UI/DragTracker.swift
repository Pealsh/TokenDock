import CoreGraphics

/// Tracks whether the pointer has moved far enough from its mouse-down
/// location to count as a drag rather than a click (2026-12-07 addition).
/// Pulled out of `ContextMenuHostingView` so the threshold logic is
/// testable without AppKit events.
struct DragTracker {
    private let threshold: CGFloat
    private var start: CGPoint?
    private(set) var isDragging: Bool = false

    init(threshold: CGFloat = 4) {
        self.threshold = threshold
    }

    /// Starts tracking a new gesture from `point` (the mouse-down
    /// location), clearing any drag state left over from a previous
    /// gesture.
    mutating func begin(at point: CGPoint) {
        start = point
        isDragging = false
    }

    /// Reports whether the pointer has moved `threshold` points or more
    /// from the location passed to `begin(at:)`. Once that happens,
    /// returns `true` for the rest of the gesture, even if a later `point`
    /// lands back near the start.
    @discardableResult
    mutating func move(to point: CGPoint) -> Bool {
        guard let start else { return isDragging }
        if !isDragging {
            let dx = point.x - start.x
            let dy = point.y - start.y
            if (dx * dx + dy * dy).squareRoot() >= threshold {
                isDragging = true
            }
        }
        return isDragging
    }
}
