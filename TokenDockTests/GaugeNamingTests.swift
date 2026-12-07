import XCTest
@testable import TokenDock

/// Moved out of `DockMenuTests` (2026-12-07 設定ウィンドウ整理): the gauge
/// toggle label now lives in the Display tab instead of the right-click
/// menu, but the naming rule itself (実際の枠名、データが無ければ汎用名) is
/// unchanged.
final class GaugeNamingTests: XCTestCase {
    func test_titles_fall_back_before_data_arrives() {
        // Claude always has a fixed window length, so its title is already
        // the short form even with no slot at all.
        XCTAssertEqual(GaugeNaming.menuTitle(for: .claude5h, slots: [:]), "Claude 5h")
        XCTAssertEqual(GaugeNaming.menuTitle(for: .claudeWeek, slots: [:]), "Claude Week")
        // Codex has no fixed window: before any data it falls back to the
        // generic id title.
        XCTAssertEqual(GaugeNaming.menuTitle(for: .codexPrimary, slots: [:]), "Codex 主枠")
        XCTAssertEqual(GaugeNaming.menuTitle(for: .codexSecondary, slots: [:]), "Codex 副枠")
    }

    func test_titles_use_actual_window_name_once_known() {
        let gauge = Gauge(id: .codexPrimary, usedPercent: 10, resetsAt: Date(), updatedAt: Date(), windowSeconds: 2_592_000)
        let slots: [GaugeID: GaugeSlot] = [
            .codexPrimary: GaugeSlot(id: .codexPrimary, gauge: gauge, message: nil)
        ]
        XCTAssertEqual(GaugeNaming.menuTitle(for: .codexPrimary, slots: slots), "Codex 30d")
    }
}
