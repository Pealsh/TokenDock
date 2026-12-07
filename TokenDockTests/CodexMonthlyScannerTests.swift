import XCTest
@testable import TokenDock

final class CodexMonthlyScannerTests: XCTestCase {

    var calendar: Calendar {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "Asia/Tokyo")!
        return cal
    }

    var month: DateInterval {
        var components = DateComponents()
        components.timeZone = calendar.timeZone
        components.year = 2026
        components.month = 12
        components.day = 1
        let start = calendar.date(from: components)!
        var endComponents = DateComponents()
        endComponents.timeZone = calendar.timeZone
        endComponents.year = 2027
        endComponents.month = 1
        endComponents.day = 1
        let end = calendar.date(from: endComponents)!
        return DateInterval(start: start, end: end)
    }

    func nowInMonth() -> Date {
        var components = DateComponents()
        components.timeZone = calendar.timeZone
        components.year = 2026
        components.month = 12
        components.day = 6
        components.hour = 12
        return calendar.date(from: components)!
    }

    func tokenCountLine(timestamp: String, input: Int, cached: Int, output: Int, total: Int, infoIsNull: Bool = false) -> String {
        let info = infoIsNull ? "null" : """
        {"total_token_usage":{"input_tokens":\(input),"cached_input_tokens":\(cached),"cache_write_input_tokens":0,"output_tokens":\(output),"reasoning_output_tokens":0,"total_tokens":\(total)},"model_context_window":258400}
        """
        return """
        {"timestamp":"\(timestamp)","type":"event_msg","payload":{"type":"token_count","info":\(info),"rate_limits":{}}}
        """
    }

    func makeTempDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try! FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    func write(_ text: String, to url: URL, modified: Date? = nil) {
        try! text.write(to: url, atomically: true, encoding: .utf8)
        if let modified {
            try! FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path)
        }
    }

    func append(_ bytes: Data, to url: URL) {
        let handle = try! FileHandle(forWritingTo: url)
        try! handle.seekToEnd()
        handle.write(bytes)
        try! handle.close()
    }

    // MARK: - parse

    func test_parse_single_session_spanning_month_start_subtracts_pre_month_total() {
        let text = [
            tokenCountLine(timestamp: "2026-11-29T23:00:00Z", input: 1000, cached: 500, output: 100, total: 1100),
            tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 3000, cached: 2200, output: 200, total: 3200)
        ].joined(separator: "\n")

        let (baseline, lastInMonth) = CodexMonthlyScanner.parse(text, month: month)

        XCTAssertEqual(baseline, CodexTokenCount(input: 1000, cached: 500, output: 100, total: 1100))
        XCTAssertEqual(lastInMonth, CodexTokenCount(input: 3000, cached: 2200, output: 200, total: 3200))
    }

    func test_parse_info_null_lines_are_skipped() {
        let text = [
            tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 0, cached: 0, output: 0, total: 0, infoIsNull: true),
            tokenCountLine(timestamp: "2026-12-06T03:00:00Z", input: 10, cached: 5, output: 2, total: 12)
        ].joined(separator: "\n")

        let (baseline, lastInMonth) = CodexMonthlyScanner.parse(text, month: month)

        XCTAssertNil(baseline)
        XCTAssertEqual(lastInMonth, CodexTokenCount(input: 10, cached: 5, output: 2, total: 12))
    }

    func test_parse_session_starting_this_month_has_nil_baseline() {
        let text = tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 10, cached: 5, output: 2, total: 12)

        let (baseline, lastInMonth) = CodexMonthlyScanner.parse(text, month: month)

        XCTAssertNil(baseline)
        XCTAssertEqual(lastInMonth?.total, 12)
    }

    // MARK: - scan

    func test_scan_single_session_spanning_month_start() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let text = [
            tokenCountLine(timestamp: "2026-11-29T23:00:00Z", input: 1000, cached: 500, output: 100, total: 1100),
            tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 3000, cached: 2200, output: 200, total: 3200)
        ].joined(separator: "\n") + "\n"
        write(text, to: dir.appendingPathComponent("rollout-a.jsonl"))

        let scanner = CodexMonthlyScanner(root: dir)
        let result = scanner.scan(now: nowInMonth(), calendar: calendar)

        XCTAssertEqual(result?.tokens, CodexTokenCount(input: 2000, cached: 1700, output: 100, total: 2100))
    }

    func test_scan_skips_files_older_than_month() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let text = tokenCountLine(timestamp: "2026-11-15T02:00:00Z", input: 10, cached: 5, output: 2, total: 12) + "\n"
        let oldFile = dir.appendingPathComponent("rollout-old.jsonl")
        write(text, to: oldFile)

        var lastMonthComponents = DateComponents()
        lastMonthComponents.timeZone = calendar.timeZone
        lastMonthComponents.year = 2026
        lastMonthComponents.month = 11
        lastMonthComponents.day = 15
        let lastMonthDate = calendar.date(from: lastMonthComponents)!
        try! FileManager.default.setAttributes([.modificationDate: lastMonthDate], ofItemAtPath: oldFile.path)

        let scanner = CodexMonthlyScanner(root: dir)
        let result = scanner.scan(now: nowInMonth(), calendar: calendar)

        XCTAssertEqual(result?.tokens.total, 0)
    }

    func test_scan_nil_when_no_logs() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let scanner = CodexMonthlyScanner(root: dir)
        let result = scanner.scan(now: nowInMonth(), calendar: calendar)

        XCTAssertNil(result)
    }

    // MARK: - incremental appends

    func test_scan_append_only_parses_new_bytes() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("rollout-a.jsonl")
        let first = tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 10, cached: 5, output: 2, total: 12) + "\n"
        write(first, to: fileURL)

        let scanner = CodexMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 12)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), first.utf8.count)

        let second = tokenCountLine(timestamp: "2026-12-06T03:00:00Z", input: 20, cached: 10, output: 5, total: 25) + "\n"
        append(Data(second.utf8), to: fileURL)

        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 25)
        XCTAssertEqual(scanner.lastScanBytesRead, second.utf8.count)

        // Nothing changed: nothing is read.
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 25)
        XCTAssertEqual(scanner.lastScanBytesRead, 0)
    }

    func test_scan_shrunk_file_is_reread_fully() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("rollout-a.jsonl")
        let two = tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 10, cached: 5, output: 2, total: 12) + "\n"
            + tokenCountLine(timestamp: "2026-12-06T03:00:00Z", input: 20, cached: 10, output: 5, total: 25) + "\n"
        write(two, to: fileURL)

        let scanner = CodexMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 25)

        let one = tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 1, cached: 0, output: 0, total: 1) + "\n"
        write(one, to: fileURL)

        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 1)
        XCTAssertEqual(scanner.lastScanBytesRead, one.utf8.count)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), one.utf8.count)
    }

    // MARK: - clamp / pre-filter

    func test_scan_session_whose_total_went_backwards_contributes_zero_not_negative() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // Pre-month total is larger than the in-month total (e.g. the
        // session's counter was reset): must not subtract from the month.
        let backwards = [
            tokenCountLine(timestamp: "2026-11-29T23:00:00Z", input: 5000, cached: 100, output: 500, total: 5500),
            tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 10, cached: 5, output: 2, total: 12)
        ].joined(separator: "\n") + "\n"
        write(backwards, to: dir.appendingPathComponent("rollout-backwards.jsonl"))
        let normal = tokenCountLine(timestamp: "2026-12-06T03:00:00Z", input: 20, cached: 4, output: 5, total: 25) + "\n"
        write(normal, to: dir.appendingPathComponent("rollout-normal.jsonl"))

        let scanner = CodexMonthlyScanner(root: dir)
        let result = scanner.scan(now: nowInMonth(), calendar: calendar)

        XCTAssertEqual(result?.tokens, CodexTokenCount(input: 20, cached: 4, output: 5, total: 25))
    }

    func test_parse_ignores_non_token_count_lines_even_with_usage_like_fields() {
        let text = [
            #"{"timestamp":"2026-12-06T01:00:00Z","type":"response_item","payload":{"type":"message","info":{"total_token_usage":{"total_tokens":999}}}}"#,
            #"{"timestamp":"2026-12-06T01:30:00Z","type":"event_msg","payload":{"type":"agent_message","message":"token_count"}}"#,
            tokenCountLine(timestamp: "2026-12-06T02:00:00Z", input: 10, cached: 5, output: 2, total: 12)
        ].joined(separator: "\n")

        let (baseline, lastInMonth) = CodexMonthlyScanner.parse(text, month: month)

        XCTAssertNil(baseline)
        XCTAssertEqual(lastInMonth?.total, 12)
    }
}
