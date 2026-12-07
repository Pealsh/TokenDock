import XCTest
@testable import TokenDock

final class ResetFormatterTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_700_000_000)

    func test_under_hour() {
        XCTAssertEqual(ResetFormatter.short(until: now + 47 * 60, now: now), "↻47m")
    }

    func test_under_day() {
        XCTAssertEqual(ResetFormatter.short(until: now + 2 * 3600 + 13 * 60, now: now), "↻2h13m")
    }

    func test_over_day() {
        XCTAssertEqual(ResetFormatter.short(until: now + 3 * 86400 + 4 * 3600 + 59 * 60, now: now), "↻3d4h")
    }

    func test_past() {
        XCTAssertEqual(ResetFormatter.short(until: now - 1, now: now), "↻--")
    }

    func test_exactly_now_is_past() {
        XCTAssertEqual(ResetFormatter.short(until: now, now: now), "↻--")
    }

    func test_59_seconds_left_floors_to_zero_minutes() {
        XCTAssertEqual(ResetFormatter.short(until: now + 59, now: now), "↻0m")
    }

    func test_absolute() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        var components = DateComponents()
        components.timeZone = calendar.timeZone
        components.year = 2026
        components.month = 12
        components.day = 6
        components.hour = 18
        components.minute = 30
        let date = calendar.date(from: components)!

        XCTAssertEqual(ResetFormatter.absolute(date, calendar: calendar), "12/6 18:30 にリセット")
    }

    func test_absolute_no_zero_padding_on_month_day_but_zero_padded_time() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Tokyo")!

        var components = DateComponents()
        components.timeZone = calendar.timeZone
        components.year = 2026
        components.month = 1
        components.day = 9
        components.hour = 8
        components.minute = 5
        let date = calendar.date(from: components)!

        XCTAssertEqual(ResetFormatter.absolute(date, calendar: calendar), "1/9 08:05 にリセット")
    }

    func test_updated_ago() {
        XCTAssertEqual(ResetFormatter.updatedAgo(now - 180, now: now), "3分前に更新")
        XCTAssertEqual(ResetFormatter.updatedAgo(now - 30, now: now), "たった今更新")
    }

    func test_updated_ago_hours() {
        XCTAssertEqual(ResetFormatter.updatedAgo(now - 3 * 3600, now: now), "3時間前に更新")
    }

    func test_updated_ago_days() {
        XCTAssertEqual(ResetFormatter.updatedAgo(now - 2 * 86400, now: now), "2日前に更新")
    }
}
