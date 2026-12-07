import XCTest
@testable import TokenDock

final class ClaudeLimitsReaderTests: XCTestCase {

    func test_both_windows() {
        let json = """
        {"rate_limits":{"five_hour":{"used_percentage":28.0,"resets_at":1800003600},"seven_day":{"used_percentage":10.0,"resets_at":1800600000}},"updated_at":1800000000.5}
        """
        let result = ClaudeLimitsReader.parse(Data(json.utf8))

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 2)

        XCTAssertEqual(gauges[0].id, .claude5h)
        XCTAssertEqual(gauges[0].usedPercent, 28.0)
        XCTAssertEqual(gauges[0].resetsAt, Date(timeIntervalSince1970: 1800003600))
        XCTAssertEqual(gauges[0].updatedAt, Date(timeIntervalSince1970: 1800000000.5))

        XCTAssertEqual(gauges[1].id, .claudeWeek)
        XCTAssertEqual(gauges[1].usedPercent, 10.0)
        XCTAssertEqual(gauges[1].resetsAt, Date(timeIntervalSince1970: 1800600000))
        XCTAssertEqual(gauges[1].updatedAt, Date(timeIntervalSince1970: 1800000000.5))
    }

    func test_only_five_hour() {
        let json = """
        {"rate_limits":{"five_hour":{"used_percentage":28.0,"resets_at":1800003600}},"updated_at":1800000000.5}
        """
        let result = ClaudeLimitsReader.parse(Data(json.utf8))

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].id, .claude5h)
    }

    func test_rate_limits_null() {
        let json = """
        {"rate_limits":null,"updated_at":1}
        """
        let result = ClaudeLimitsReader.parse(Data(json.utf8))
        XCTAssertEqual(result, .missing("プラン上限のデータがありません"))
    }

    func test_neither_window_present() {
        let json = """
        {"rate_limits":{},"updated_at":1}
        """
        let result = ClaudeLimitsReader.parse(Data(json.utf8))
        XCTAssertEqual(result, .missing("プラン上限のデータがありません"))
    }

    func test_missing_updated_at_is_corrupt() {
        let json = """
        {"rate_limits":{"five_hour":{"used_percentage":28.0,"resets_at":1800003600}}}
        """
        let result = ClaudeLimitsReader.parse(Data(json.utf8))
        XCTAssertEqual(result, .corrupt)
    }

    func test_corrupt() {
        let result = ClaudeLimitsReader.parse(Data("{\"rate_li".utf8))
        XCTAssertEqual(result, .corrupt)
    }

    func test_ignores_unknown_keys() {
        let json = """
        {"rate_limits":{"five_hour":{"used_percentage":28.0,"resets_at":1800003600,"extra":"x"},"other_window":{"used_percentage":1.0,"resets_at":1}},"updated_at":1800000000.5,"extra_top":true}
        """
        let result = ClaudeLimitsReader.parse(Data(json.utf8))
        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].id, .claude5h)
    }

    func test_missing_file() {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClaudeLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
            .appendingPathComponent("claude-limits.json")
        let result = ClaudeLimitsReader.read(from: url)
        XCTAssertEqual(result, .missing("Claude Code を1回起動してください"))
    }

    func test_read_from_existing_file() throws {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ClaudeLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let url = dir.appendingPathComponent("claude-limits.json")
        let json = """
        {"rate_limits":{"five_hour":{"used_percentage":28.0,"resets_at":1800003600}},"updated_at":1800000000.5}
        """
        try json.write(to: url, atomically: true, encoding: .utf8)

        let result = ClaudeLimitsReader.read(from: url)
        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].id, .claude5h)
    }

    func test_default_url() {
        let expected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TokenDock/claude-limits.json")
        XCTAssertEqual(ClaudeLimitsReader.defaultURL, expected)
    }
}
