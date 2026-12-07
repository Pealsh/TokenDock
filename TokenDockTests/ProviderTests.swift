import XCTest
@testable import TokenDock

final class ProviderTests: XCTestCase {
    func test_display_names() {
        XCTAssertEqual(Provider.claude.displayName, "Claude")
        XCTAssertEqual(Provider.codex.displayName, "Codex")
    }

    func test_month_slots_map_extra_index_to_provider() {
        XCTAssertEqual(MonthSlots.provider(atExtraIndex: 0, showClaudeMonth: true, showCodexMonth: true), .claude)
        XCTAssertEqual(MonthSlots.provider(atExtraIndex: 1, showClaudeMonth: true, showCodexMonth: true), .codex)
        XCTAssertEqual(MonthSlots.provider(atExtraIndex: 0, showClaudeMonth: false, showCodexMonth: true), .codex)
        XCTAssertNil(MonthSlots.provider(atExtraIndex: 1, showClaudeMonth: false, showCodexMonth: true))
    }

    func test_detail_title_uses_provider_display_name() {
        XCTAssertEqual(GaugeSlot(id: .codexPrimary, gauge: nil, message: nil).detailTitle, "Codex CX")
        XCTAssertEqual(GaugeSlot(id: .claude5h, gauge: nil, message: nil).detailTitle, "Claude 5h")
    }
}
