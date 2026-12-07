import XCTest
@testable import TokenDock

/// `OnboardingPage` is the pure navigation model behind the 初回の案内
/// window (spec §3): 3 pages, 次へ/戻る moves one at a time, 始める only
/// appears on the last page.
final class OnboardingTests: XCTestCase {

    func test_three_pages_in_order() {
        XCTAssertEqual(OnboardingPage.allCases, [.intro, .accounts, .keychain])
    }

    func test_next_advances_one_page_at_a_time() {
        XCTAssertEqual(OnboardingPage.intro.next, .accounts)
        XCTAssertEqual(OnboardingPage.accounts.next, .keychain)
    }

    func test_next_is_nil_on_last_page() {
        XCTAssertNil(OnboardingPage.keychain.next)
    }

    func test_previous_moves_one_page_back() {
        XCTAssertEqual(OnboardingPage.keychain.previous, .accounts)
        XCTAssertEqual(OnboardingPage.accounts.previous, .intro)
    }

    func test_previous_is_nil_on_first_page() {
        XCTAssertNil(OnboardingPage.intro.previous)
    }

    func test_isLast_only_true_on_keychain_page() {
        XCTAssertFalse(OnboardingPage.intro.isLast)
        XCTAssertFalse(OnboardingPage.accounts.isLast)
        XCTAssertTrue(OnboardingPage.keychain.isLast)
    }

    // MARK: - DEBUG `-OnboardingPage 1|2|3` mapping

    func test_page_from_oneBasedArgument_maps_1_2_3() {
        XCTAssertEqual(OnboardingPage(oneBasedArgument: "1"), .intro)
        XCTAssertEqual(OnboardingPage(oneBasedArgument: "2"), .accounts)
        XCTAssertEqual(OnboardingPage(oneBasedArgument: "3"), .keychain)
    }

    func test_page_from_oneBasedArgument_rejects_out_of_range_or_junk() {
        XCTAssertNil(OnboardingPage(oneBasedArgument: "0"))
        XCTAssertNil(OnboardingPage(oneBasedArgument: "4"))
        XCTAssertNil(OnboardingPage(oneBasedArgument: "nope"))
    }
}
