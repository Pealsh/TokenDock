import XCTest
@testable import TokenDock

@MainActor
final class VisibleSlotsTests: XCTestCase {

    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func gauge(_ id: GaugeID) -> Gauge {
        Gauge(id: id, usedPercent: 10, resetsAt: now.addingTimeInterval(3600), updatedAt: now)
    }

    func slot(_ id: GaugeID) -> GaugeSlot {
        GaugeSlot(id: id, gauge: gauge(id), message: nil)
    }

    func test_all_enabled_nothing_disabled_returns_gauges_then_months_in_order() {
        let slots: [GaugeID: GaugeSlot] = [
            .claude5h: slot(.claude5h),
            .claudeWeek: slot(.claudeWeek),
            .codexPrimary: slot(.codexPrimary)
        ]

        let items = VisibleSlots.items(
            slots: slots,
            enabledGauges: Set(GaugeID.allCases),
            showClaudeMonth: true,
            showCodexMonth: true,
            disabledProviders: []
        )

        XCTAssertEqual(items, [
            .gauge(slot(.claude5h)),
            .gauge(slot(.claudeWeek)),
            .gauge(slot(.codexPrimary)),
            .month(.claude),
            .month(.codex)
        ])
    }

    /// Disabling Claude removes both Claude gauges and the Claude Token
    /// tile, leaving Codex's gauge and Token tile untouched, and the
    /// count/order of what remains matches exactly what's left.
    func test_disabled_claude_removes_claude_gauges_and_claude_month() {
        let slots: [GaugeID: GaugeSlot] = [
            .claude5h: slot(.claude5h),
            .claudeWeek: slot(.claudeWeek),
            .codexPrimary: slot(.codexPrimary)
        ]

        let items = VisibleSlots.items(
            slots: slots,
            enabledGauges: Set(GaugeID.allCases),
            showClaudeMonth: true,
            showCodexMonth: true,
            disabledProviders: [.claude]
        )

        XCTAssertEqual(items, [
            .gauge(slot(.codexPrimary)),
            .month(.codex)
        ])
        XCTAssertFalse(items.contains { if case .gauge(let s) = $0 { return s.id.provider == .claude } else { return false } })
        XCTAssertFalse(items.contains(.month(.claude)))
    }

    func test_disabled_codex_removes_codex_gauges_and_codex_month() {
        let slots: [GaugeID: GaugeSlot] = [
            .claude5h: slot(.claude5h),
            .codexPrimary: slot(.codexPrimary),
            .codexSecondary: slot(.codexSecondary)
        ]

        let items = VisibleSlots.items(
            slots: slots,
            enabledGauges: Set(GaugeID.allCases),
            showClaudeMonth: true,
            showCodexMonth: true,
            disabledProviders: [.codex]
        )

        XCTAssertEqual(items, [
            .gauge(slot(.claude5h)),
            .month(.claude)
        ])
    }

    func test_showMonth_false_already_hides_tile_independent_of_disabled() {
        let slots: [GaugeID: GaugeSlot] = [.claude5h: slot(.claude5h)]

        let items = VisibleSlots.items(
            slots: slots,
            enabledGauges: Set(GaugeID.allCases),
            showClaudeMonth: false,
            showCodexMonth: false,
            disabledProviders: []
        )

        XCTAssertEqual(items, [.gauge(slot(.claude5h))])
    }

    func test_enabledGauges_filters_before_disabled_check() {
        let slots: [GaugeID: GaugeSlot] = [
            .claude5h: slot(.claude5h),
            .claudeWeek: slot(.claudeWeek)
        ]

        let items = VisibleSlots.items(
            slots: slots,
            enabledGauges: [.claude5h],
            showClaudeMonth: false,
            showCodexMonth: false,
            disabledProviders: []
        )

        XCTAssertEqual(items, [.gauge(slot(.claude5h))])
    }

    func test_everything_disabled_and_hidden_returns_empty() {
        let items = VisibleSlots.items(
            slots: [:],
            enabledGauges: [],
            showClaudeMonth: false,
            showCodexMonth: false,
            disabledProviders: [.claude, .codex]
        )

        XCTAssertEqual(items, [])
    }
}
