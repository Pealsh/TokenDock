import XCTest
@testable import TokenDock

final class RingViewTests: XCTestCase {
    /// The number and the color come from the same rounded-down value, so
    /// a ring that reads "50" is never green.
    func test_displayed_number_and_level_agree() {
        XCTAssertEqual(RingView.displayedRemaining(50.4), 50)
        XCTAssertEqual(RingView.level(forRemaining: 50.4), .yellow)
        XCTAssertEqual(RingView.displayedRemaining(50.99), 50)
        XCTAssertEqual(RingView.level(forRemaining: 50.99), .yellow)
        XCTAssertEqual(RingView.displayedRemaining(51), 51)
        XCTAssertEqual(RingView.level(forRemaining: 51), .green)
        XCTAssertEqual(RingView.level(forRemaining: 10.7), .orange)
        XCTAssertEqual(RingView.level(forRemaining: 5.9), .red)
    }
}
