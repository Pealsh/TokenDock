import XCTest
@testable import TokenDock

final class DragTrackerTests: XCTestCase {

    func test_initial_state_is_not_dragging() {
        let tracker = DragTracker()
        XCTAssertFalse(tracker.isDragging)
    }

    func test_move_below_threshold_is_not_a_drag() {
        var tracker = DragTracker()
        tracker.begin(at: CGPoint(x: 0, y: 0))

        let result = tracker.move(to: CGPoint(x: 3, y: 0))

        XCTAssertFalse(result)
        XCTAssertFalse(tracker.isDragging)
    }

    func test_move_at_or_above_threshold_is_a_drag() {
        var tracker = DragTracker()
        tracker.begin(at: CGPoint(x: 0, y: 0))

        let result = tracker.move(to: CGPoint(x: 5, y: 0))

        XCTAssertTrue(result)
        XCTAssertTrue(tracker.isDragging)
    }

    /// Once the threshold is crossed, later points that land close to the
    /// start must still report a drag.
    func test_once_dragging_stays_dragging_even_if_point_returns_near_start() {
        var tracker = DragTracker()
        tracker.begin(at: CGPoint(x: 0, y: 0))

        XCTAssertTrue(tracker.move(to: CGPoint(x: 5, y: 0)))
        XCTAssertTrue(tracker.move(to: CGPoint(x: 1, y: 0)))
        XCTAssertTrue(tracker.isDragging)
    }

    func test_begin_resets_previous_drag_state() {
        var tracker = DragTracker()
        tracker.begin(at: CGPoint(x: 0, y: 0))
        _ = tracker.move(to: CGPoint(x: 5, y: 0))
        XCTAssertTrue(tracker.isDragging)

        tracker.begin(at: CGPoint(x: 100, y: 100))

        XCTAssertFalse(tracker.isDragging)
    }

    func test_custom_threshold_is_respected() {
        var tracker = DragTracker(threshold: 10)
        tracker.begin(at: CGPoint(x: 0, y: 0))

        XCTAssertFalse(tracker.move(to: CGPoint(x: 5, y: 0)))
        XCTAssertTrue(tracker.move(to: CGPoint(x: 11, y: 0)))
    }
}
