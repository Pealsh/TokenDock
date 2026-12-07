import XCTest
@testable import TokenDock

final class GaugeTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func g(used: Double, resetIn: TimeInterval) -> Gauge {
        Gauge(id: .claude5h, usedPercent: used, resetsAt: now.addingTimeInterval(resetIn), updatedAt: now)
    }

    func test_remaining_is_100_minus_used() {
        XCTAssertEqual(g(used: 28, resetIn: 3600).remainingPercent(now: now), 72)
    }

    func test_remaining_clamped_when_over_100() {
        XCTAssertEqual(g(used: 130, resetIn: 3600).remainingPercent(now: now), 0)
    }

    func test_remaining_clamped_when_negative() {
        XCTAssertEqual(g(used: -5, resetIn: 3600).remainingPercent(now: now), 100)
    }

    func test_remaining_is_100_after_reset() {
        XCTAssertEqual(g(used: 90, resetIn: -1).remainingPercent(now: now), 100)
    }

    func test_labels() {
        XCTAssertEqual(GaugeID.claudeWeek.label, "Week")
        XCTAssertEqual(GaugeID.codexPrimary.label, "CX")
    }

    func test_provider() {
        XCTAssertEqual(GaugeID.claude5h.provider, .claude)
        XCTAssertEqual(GaugeID.claudeWeek.provider, .claude)
        XCTAssertEqual(GaugeID.codexPrimary.provider, .codex)
        XCTAssertEqual(GaugeID.codexSecondary.provider, .codex)
    }

    func test_fixedWindowSeconds() {
        XCTAssertEqual(GaugeID.claude5h.fixedWindowSeconds, 18_000)
        XCTAssertEqual(GaugeID.claudeWeek.fixedWindowSeconds, 604_800)
        XCTAssertNil(GaugeID.codexPrimary.fixedWindowSeconds)
        XCTAssertNil(GaugeID.codexSecondary.fixedWindowSeconds)
    }

    // MARK: - GaugeSlot window label / detail title

    func test_windowLabelText_uses_gauge_windowSeconds_when_present() {
        let gauge = Gauge(id: .codexPrimary, usedPercent: 5, resetsAt: now, updatedAt: now, windowSeconds: 2_592_000)
        let slot = GaugeSlot(id: .codexPrimary, gauge: gauge, message: nil)

        XCTAssertEqual(slot.windowLabelText, "30d")
        XCTAssertEqual(slot.detailTitle, "Codex 30d")
    }

    func test_windowLabelText_falls_back_to_fixed_window_for_claude() {
        let slot = GaugeSlot(id: .claudeWeek, gauge: nil, message: "x")

        XCTAssertEqual(slot.windowLabelText, "Week")
        XCTAssertEqual(slot.detailTitle, "Claude Week")
    }

    func test_windowLabelText_falls_back_to_static_label_for_codex_without_data() {
        let slot = GaugeSlot(id: .codexPrimary, gauge: nil, message: "x")

        XCTAssertEqual(slot.windowLabelText, "CX")
        XCTAssertEqual(slot.detailTitle, "Codex CX")
    }
}
