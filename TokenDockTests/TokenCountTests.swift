import XCTest
@testable import TokenDock

final class TokenCountTests: XCTestCase {
    func test_total() {
        let count = TokenCount(input: 1, output: 2, cacheCreation: 3, cacheRead: 4)
        XCTAssertEqual(count.total, 10)
    }

    func test_plus() {
        let a = TokenCount(input: 1, output: 2, cacheCreation: 3, cacheRead: 4)
        let b = TokenCount(input: 10, output: 20, cacheCreation: 30, cacheRead: 40)
        let sum = a + b
        XCTAssertEqual(sum, TokenCount(input: 11, output: 22, cacheCreation: 33, cacheRead: 44))
    }

    func test_compact() {
        XCTAssertEqual(TokenFormatter.compact(0), "0")
        XCTAssertEqual(TokenFormatter.compact(950), "950")
        XCTAssertEqual(TokenFormatter.compact(1_234), "1.2K")
        XCTAssertEqual(TokenFormatter.compact(12_345_678), "12.3M")
        XCTAssertEqual(TokenFormatter.compact(3_400_000_000), "3.4B")
        XCTAssertEqual(TokenFormatter.compact(999_999), "1.0M")
    }
}
