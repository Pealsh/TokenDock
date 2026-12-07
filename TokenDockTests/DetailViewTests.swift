import XCTest
@testable import TokenDock

final class DetailViewTests: XCTestCase {
    let resetsAt = Date(timeIntervalSince1970: 1_800_000_000)

    func gauge(used: Double) -> Gauge {
        Gauge(id: .claude5h, usedPercent: used, resetsAt: resetsAt, updatedAt: resetsAt.addingTimeInterval(-600))
    }

    func test_before_reset_shows_used_and_reset_time() {
        let now = resetsAt.addingTimeInterval(-60)
        XCTAssertEqual(DetailView.usedText(gauge(used: 27.6), title: "Claude 5時間枠", now: now), "Claude 5時間枠 使用28%")
        XCTAssertEqual(DetailView.resetText(gauge(used: 27.6), now: now, calendar: .current),
                       ResetFormatter.absolute(resetsAt, calendar: .current))
    }

    func test_after_reset_shows_zero_and_reset_done() {
        for now in [resetsAt, resetsAt.addingTimeInterval(3600)] {
            XCTAssertEqual(DetailView.usedText(gauge(used: 93), title: "Claude 5時間枠", now: now), "Claude 5時間枠 使用0%")
            XCTAssertEqual(DetailView.resetText(gauge(used: 93), now: now, calendar: .current), "リセット済み")
        }
    }
}
