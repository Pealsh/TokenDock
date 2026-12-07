import XCTest
@testable import TokenDock

final class CodexLimitsReaderTests: XCTestCase {

    // MARK: - parse

    func test_primary_only() {
        let line = """
        {"timestamp":"2026-12-05T08:01:40.123Z","ordinal":12,"type":"event_msg","payload":{"type":"token_count","info":{},"rate_limits":{"limit_id":"codex","limit_name":null,"primary":{"used_percent":5.0,"window_minutes":43200,"resets_at":1797549005},"secondary":null,"credits":{"has_credits":false,"unlimited":false,"balance":null},"individual_limit":null,"spend_control_reached":null,"plan_type":"free","rate_limit_reached_type":null}}}
        """
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let result = CodexLimitsReader.parse(jsonl: line, updatedAt: updatedAt)

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].id, .codexPrimary)
        XCTAssertEqual(gauges[0].usedPercent, 5.0)
        XCTAssertEqual(gauges[0].resetsAt, Date(timeIntervalSince1970: 1797549005))
        XCTAssertEqual(gauges[0].updatedAt, updatedAt)
        XCTAssertEqual(gauges[0].windowSeconds, 43_200 * 60)
    }

    func test_with_secondary() {
        let line = """
        {"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":5.0,"window_minutes":43200,"resets_at":1797549005},"secondary":{"used_percent":12.0,"window_minutes":10080,"resets_at":1797600000}}}}
        """
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let result = CodexLimitsReader.parse(jsonl: line, updatedAt: updatedAt)

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 2)
        XCTAssertEqual(gauges[0].id, .codexPrimary)
        XCTAssertEqual(gauges[0].usedPercent, 5.0)
        XCTAssertEqual(gauges[1].id, .codexSecondary)
        XCTAssertEqual(gauges[1].usedPercent, 12.0)
        XCTAssertEqual(gauges[1].resetsAt, Date(timeIntervalSince1970: 1797600000))
    }

    func test_last_matching_line_wins() {
        let line1 = """
        {"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":5.0,"window_minutes":43200,"resets_at":1797549005},"secondary":null}}}
        """
        let line2 = """
        {"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":9.0,"window_minutes":43200,"resets_at":1797549999},"secondary":null}}}
        """
        let jsonl = [line1, line2].joined(separator: "\n")
        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let result = CodexLimitsReader.parse(jsonl: jsonl, updatedAt: updatedAt)

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].usedPercent, 9.0)
        XCTAssertEqual(gauges[0].resetsAt, Date(timeIntervalSince1970: 1797549999))
    }

    /// The log exists but has no usable line: keep the previous value
    /// (`.corrupt`), don't claim Codex was never run.
    func test_no_rate_limits_lines() {
        let jsonl = """
        {"type":"event_msg","payload":{"type":"other_thing"}}
        {"type":"event_msg","payload":{"type":"token_count","rate_limits":null}}
        """
        let result = CodexLimitsReader.parse(jsonl: jsonl, updatedAt: Date())
        XCTAssertEqual(result, .corrupt)
    }

    func test_primary_null_with_secondary_is_skipped() {
        let jsonl = """
        {"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":null,"secondary":{"used_percent":12.0,"window_minutes":10080,"resets_at":1797600000}}}}
        """
        let result = CodexLimitsReader.parse(jsonl: jsonl, updatedAt: Date())
        XCTAssertEqual(result, .corrupt)
    }

    func test_skips_broken_lines() {
        let goodLine = """
        {"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":5.0,"window_minutes":43200,"resets_at":1797549005},"secondary":null}}}
        """
        let jsonl = [
            "not json at all {{{",
            "{\"incomplete\":",
            goodLine
        ].joined(separator: "\n")

        let updatedAt = Date(timeIntervalSince1970: 1_700_000_000)
        let result = CodexLimitsReader.parse(jsonl: jsonl, updatedAt: updatedAt)

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].usedPercent, 5.0)
    }

    // MARK: - latestLog

    func test_latest_log_picks_newest_mtime() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let older = dir.appendingPathComponent("rollout-2026-12-04.jsonl")
        let newer = dir.appendingPathComponent("rollout-2026-12-05.jsonl")
        try "old".write(to: older, atomically: true, encoding: .utf8)
        try "new".write(to: newer, atomically: true, encoding: .utf8)

        var olderAttrs = try fm.attributesOfItem(atPath: older.path)
        olderAttrs[.modificationDate] = Date(timeIntervalSince1970: 1_764_000_000)
        try fm.setAttributes(olderAttrs, ofItemAtPath: older.path)

        var newerAttrs = try fm.attributesOfItem(atPath: newer.path)
        newerAttrs[.modificationDate] = Date(timeIntervalSince1970: 1_764_100_000)
        try fm.setAttributes(newerAttrs, ofItemAtPath: newer.path)

        let result = CodexLimitsReader.latestLog(in: dir)
        XCTAssertEqual(result?.resolvingSymlinksInPath().path, newer.resolvingSymlinksInPath().path)
    }

    func test_latest_log_nil_when_empty() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        XCTAssertNil(CodexLimitsReader.latestLog(in: dir))
    }

    func test_latest_log_nil_when_root_missing() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-missing-\(UUID().uuidString)", isDirectory: true)
        XCTAssertNil(CodexLimitsReader.latestLog(in: dir))
    }

    // MARK: - tail

    func test_tail_reads_only_last_bytes() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let url = dir.appendingPathComponent("rollout-big.jsonl")
        let padding = String(repeating: "x", count: 2000)
        var lines: [String] = []
        for i in 0..<1000 {
            lines.append("{\"line\":\(i),\"padding\":\"\(padding)\"}")
        }
        let lastLine = "{\"line\":\"last\",\"marker\":\"END_OF_FILE_MARKER\"}"
        lines.append(lastLine)
        let content = lines.joined(separator: "\n")
        XCTAssertGreaterThan(content.utf8.count, 1_000_000)
        try content.write(to: url, atomically: true, encoding: .utf8)

        let result = CodexLimitsReader.tail(of: url, maxBytes: 256 * 1024)
        XCTAssertLessThanOrEqual(result.utf8.count, 256 * 1024)
        XCTAssertTrue(result.contains("END_OF_FILE_MARKER"))
    }

    func test_tail_returns_whole_content_when_smaller_than_max() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let url = dir.appendingPathComponent("rollout-small.jsonl")
        let content = "{\"line\":1}\n{\"line\":2}"
        try content.write(to: url, atomically: true, encoding: .utf8)

        let result = CodexLimitsReader.tail(of: url, maxBytes: 256 * 1024)
        XCTAssertEqual(result, content)
    }

    func test_tail_unreadable_file_returns_empty() {
        let fm = FileManager.default
        let url = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-nope-\(UUID().uuidString).jsonl")
        let result = CodexLimitsReader.tail(of: url, maxBytes: 256 * 1024)
        XCTAssertEqual(result, "")
    }

    // MARK: - read

    func test_read_missing_root() {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-noroot-\(UUID().uuidString)", isDirectory: true)
        let result = CodexLimitsReader.read(root: dir)
        XCTAssertEqual(result, .missing("Codex を1回起動してください"))
    }

    func test_read_no_log_file() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let result = CodexLimitsReader.read(root: dir)
        XCTAssertEqual(result, .missing("Codex を1回起動してください"))
    }

    func test_read_no_usable_line() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let url = dir.appendingPathComponent("rollout-nothing.jsonl")
        try "{\"type\":\"event_msg\",\"payload\":{\"type\":\"other\"}}".write(to: url, atomically: true, encoding: .utf8)

        let result = CodexLimitsReader.read(root: dir)
        XCTAssertEqual(result, .corrupt)
    }

    func test_read_from_existing_log() throws {
        let fm = FileManager.default
        let dir = fm.temporaryDirectory.appendingPathComponent("CodexLimitsReaderTests-\(UUID().uuidString)", isDirectory: true)
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: dir) }

        let url = dir.appendingPathComponent("rollout-2026-12-05.jsonl")
        let line = """
        {"type":"event_msg","payload":{"type":"token_count","rate_limits":{"primary":{"used_percent":5.0,"window_minutes":43200,"resets_at":1797549005},"secondary":null}}}
        """
        try line.write(to: url, atomically: true, encoding: .utf8)

        let mtime = Date(timeIntervalSince1970: 1_764_100_000)
        var attrs = try fm.attributesOfItem(atPath: url.path)
        attrs[.modificationDate] = mtime
        try fm.setAttributes(attrs, ofItemAtPath: url.path)

        let result = CodexLimitsReader.read(root: dir)
        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].id, .codexPrimary)
        XCTAssertEqual(gauges[0].usedPercent, 5.0)
        XCTAssertEqual(gauges[0].updatedAt, mtime)
    }

    func test_default_root() {
        let expected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions")
        XCTAssertEqual(CodexLimitsReader.defaultRoot, expected)
    }
}
