import XCTest
@testable import TokenDock

final class GaugeLevelTests: XCTestCase {
    func test_levels() {
        XCTAssertEqual(GaugeLevel.forRemaining(51), .green)
        XCTAssertEqual(GaugeLevel.forRemaining(50), .yellow)
        XCTAssertEqual(GaugeLevel.forRemaining(11), .yellow)
        XCTAssertEqual(GaugeLevel.forRemaining(10), .orange)
        XCTAssertEqual(GaugeLevel.forRemaining(6), .orange)
        XCTAssertEqual(GaugeLevel.forRemaining(5), .red)
        XCTAssertEqual(GaugeLevel.forRemaining(0), .red)
    }

    func test_levels_non_integer_boundaries() {
        XCTAssertEqual(GaugeLevel.forRemaining(50.5), .green)
        XCTAssertEqual(GaugeLevel.forRemaining(10.5), .yellow)
        XCTAssertEqual(GaugeLevel.forRemaining(5.5), .orange)
    }
}
