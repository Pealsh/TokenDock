import XCTest
@testable import TokenDock

final class WindowNameTests: XCTestCase {
    func test_known_windows() {
        XCTAssertEqual(WindowName.label(seconds: 18_000), "5h")
        XCTAssertEqual(WindowName.label(seconds: 604_800), "Week")
        XCTAssertEqual(WindowName.label(seconds: 2_592_000), "30d")
    }

    func test_divisible_by_day_falls_back_to_days() {
        XCTAssertEqual(WindowName.label(seconds: 172_800), "2d")
        XCTAssertEqual(WindowName.label(seconds: 86_400), "1d")
    }

    func test_other_falls_back_to_hours() {
        XCTAssertEqual(WindowName.label(seconds: 36_000), "10h")
        XCTAssertEqual(WindowName.label(seconds: 43_200), "12h")
    }

    func test_under_an_hour_is_minutes() {
        XCTAssertEqual(WindowName.label(seconds: 1_800), "30m")
        XCTAssertEqual(WindowName.label(seconds: 300), "5m")
        XCTAssertEqual(WindowName.label(seconds: 3_600), "1h")
    }

    func test_under_a_minute_floors_to_1m() {
        XCTAssertEqual(WindowName.label(seconds: 1), "1m")
        XCTAssertEqual(WindowName.label(seconds: 30), "1m")
        XCTAssertEqual(WindowName.label(seconds: 59), "1m")
    }
}
