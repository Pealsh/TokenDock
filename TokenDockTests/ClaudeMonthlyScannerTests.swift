import XCTest
@testable import TokenDock

final class ClaudeMonthlyScannerTests: XCTestCase {

    // 2026-12 in Asia/Tokyo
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

    func line(id: String, requestId: String, timestamp: String, input: Int = 1, output: Int = 2, cacheCreation: Int = 3, cacheRead: Int = 4, type: String = "assistant") -> String {
        """
        {"parentUuid":"p","isSidechain":false,"message":{"id":"\(id)","model":"claude-opus-5-5","usage":{"input_tokens":\(input),"cache_creation_input_tokens":\(cacheCreation),"cache_read_input_tokens":\(cacheRead),"output_tokens":\(output)}},"requestId":"\(requestId)","type":"\(type)","uuid":"u","timestamp":"\(timestamp)"}
        """
    }

    func test_parse_sums_assistant_usage() {
        let text = [
            line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z", input: 2, output: 903, cacheCreation: 1082, cacheRead: 269589),
            line(id: "msg_2", requestId: "req_2", timestamp: "2026-12-06T03:00:00.000Z", input: 5, output: 10, cacheCreation: 0, cacheRead: 0)
        ].joined(separator: "\n")

        let result = ClaudeMonthlyScanner.parse(text, month: month)

        XCTAssertEqual(result.count, 2)
        XCTAssertEqual(result["msg_1|req_1"], TokenCount(input: 2, output: 903, cacheCreation: 1082, cacheRead: 269589))
        XCTAssertEqual(result["msg_2|req_2"], TokenCount(input: 5, output: 10, cacheCreation: 0, cacheRead: 0))
    }

    func test_parse_dedupes_same_id_and_request() {
        let text = [
            line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z"),
            line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z")
        ].joined(separator: "\n")

        let result = ClaudeMonthlyScanner.parse(text, month: month)

        XCTAssertEqual(result.count, 1)
    }

    func test_parse_ignores_other_months() {
        let text = [
            line(id: "msg_before", requestId: "req_before", timestamp: "2026-11-30T14:59:59Z"),
            line(id: "msg_after", requestId: "req_after", timestamp: "2026-11-30T15:00:00Z")
        ].joined(separator: "\n")

        let result = ClaudeMonthlyScanner.parse(text, month: month)

        XCTAssertNil(result["msg_before|req_before"])
        XCTAssertNotNil(result["msg_after|req_after"])
        XCTAssertEqual(result.count, 1)
    }

    func test_parse_ignores_non_assistant_and_broken_lines() {
        let text = [
            line(id: "msg_user", requestId: "req_user", timestamp: "2026-12-06T02:10:02.507Z", type: "user"),
            "{not valid json",
            "",
            "{\"type\":\"summary\"}",
            line(id: "msg_ok", requestId: "req_ok", timestamp: "2026-12-06T02:10:02.507Z")
        ].joined(separator: "\n")

        let result = ClaudeMonthlyScanner.parse(text, month: month)

        XCTAssertEqual(result.count, 1)
        XCTAssertNotNil(result["msg_ok|req_ok"])
    }

    // MARK: - scan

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

    func nowInMonth() -> Date {
        var components = DateComponents()
        components.timeZone = calendar.timeZone
        components.year = 2026
        components.month = 12
        components.day = 6
        components.hour = 12
        return calendar.date(from: components)!
    }

    func test_scan_dedupes_across_files() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let text = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z", input: 2, output: 903, cacheCreation: 1082, cacheRead: 269589) + "\n"
        write(text, to: dir.appendingPathComponent("a.jsonl"))
        write(text, to: dir.appendingPathComponent("b.jsonl"))

        let scanner = ClaudeMonthlyScanner(root: dir)
        let result = scanner.scan(now: nowInMonth(), calendar: calendar)

        XCTAssertEqual(result?.tokens, TokenCount(input: 2, output: 903, cacheCreation: 1082, cacheRead: 269589))
    }

    func test_scan_skips_files_older_than_month() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let text = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        let oldFile = dir.appendingPathComponent("old.jsonl")
        write(text, to: oldFile)

        var lastMonthComponents = DateComponents()
        lastMonthComponents.timeZone = calendar.timeZone
        lastMonthComponents.year = 2026
        lastMonthComponents.month = 11
        lastMonthComponents.day = 15
        let lastMonthDate = calendar.date(from: lastMonthComponents)!
        try! FileManager.default.setAttributes([.modificationDate: lastMonthDate], ofItemAtPath: oldFile.path)

        let scanner = ClaudeMonthlyScanner(root: dir)
        let result = scanner.scan(now: nowInMonth(), calendar: calendar)

        // The file exists, but it predates this month, so it isn't counted.
        XCTAssertEqual(result?.tokens.total, 0)
    }

    func test_scan_reuses_cache_for_unchanged_files() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("a.jsonl")
        let text = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        write(text, to: fileURL)

        let scanner = ClaudeMonthlyScanner(root: dir)
        let first = scanner.scan(now: nowInMonth(), calendar: calendar)
        XCTAssertEqual(first?.tokens.total, 10)

        // Second scan, file unchanged: cache should produce the same result.
        let second = scanner.scan(now: nowInMonth(), calendar: calendar)
        XCTAssertEqual(second?.tokens.total, 10)

        // Append a new line: total should grow.
        let appended = text + line(id: "msg_2", requestId: "req_2", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        write(appended, to: fileURL)

        let third = scanner.scan(now: nowInMonth(), calendar: calendar)
        XCTAssertEqual(third?.tokens.total, 20)
    }

    func test_scan_nil_when_no_logs() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let scanner = ClaudeMonthlyScanner(root: dir)
        let result = scanner.scan(now: nowInMonth(), calendar: calendar)

        XCTAssertNil(result)
    }

    // MARK: - incremental reads

    func append(_ bytes: Data, to url: URL) {
        let handle = try! FileHandle(forWritingTo: url)
        try! handle.seekToEnd()
        handle.write(bytes)
        try! handle.close()
    }

    func test_scan_append_parses_only_new_bytes() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("a.jsonl")
        let first = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        write(first, to: fileURL)

        let scanner = ClaudeMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 10)
        XCTAssertEqual(scanner.lastScanBytesRead, first.utf8.count)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), first.utf8.count)

        let second = line(id: "msg_2", requestId: "req_2", timestamp: "2026-12-06T02:20:00.000Z") + "\n"
        append(Data(second.utf8), to: fileURL)

        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 20)
        // Only the appended line was read, not the whole file again.
        XCTAssertEqual(scanner.lastScanBytesRead, second.utf8.count)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), first.utf8.count + second.utf8.count)

        // Nothing changed: nothing is read.
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 20)
        XCTAssertEqual(scanner.lastScanBytesRead, 0)
    }

    func test_scan_shrunk_file_is_reread_fully() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("a.jsonl")
        let two = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
            + line(id: "msg_2", requestId: "req_2", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        write(two, to: fileURL)

        let scanner = ClaudeMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 20)

        // Rewritten shorter with a different entry: old entries must disappear.
        let one = line(id: "msg_3", requestId: "req_3", timestamp: "2026-12-06T02:10:02.507Z", input: 100) + "\n"
        write(one, to: fileURL)

        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 109)
        XCTAssertEqual(scanner.lastScanBytesRead, one.utf8.count)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), one.utf8.count)
    }

    func test_scan_mtime_going_backwards_rereads_fully() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("a.jsonl")
        let original = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z", input: 1) + "\n"
        write(original, to: fileURL, modified: nowInMonth())

        let scanner = ClaudeMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 10)

        // Same size, different content, older mtime (e.g. restored from a backup).
        let replaced = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z", input: 5) + "\n"
        XCTAssertEqual(replaced.utf8.count, original.utf8.count)
        write(replaced, to: fileURL, modified: nowInMonth().addingTimeInterval(-3600))

        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 14)
        XCTAssertEqual(scanner.lastScanBytesRead, replaced.utf8.count)
    }

    func test_scan_trailing_partial_line_counts_only_once_completed() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("a.jsonl")
        let complete = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        let pending = line(id: "msg_2", requestId: "req_2", timestamp: "2026-12-06T02:10:02.507Z")
        let cut = pending.utf8.count / 2
        let head = Data(pending.utf8.prefix(cut))
        let rest = Data(pending.utf8.dropFirst(cut)) + Data("\n".utf8)

        write(complete, to: fileURL)
        append(head, to: fileURL)

        let scanner = ClaudeMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 10)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), complete.utf8.count)

        append(rest, to: fileURL)

        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 20)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), complete.utf8.count + pending.utf8.count + 1)
        // Re-read starts at the start of the once-partial line.
        XCTAssertEqual(scanner.lastScanBytesRead, pending.utf8.count + 1)
    }

    func test_scan_partial_multibyte_tail_does_not_drop_file() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        let fileURL = dir.appendingPathComponent("a.jsonl")
        let complete = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        write(complete, to: fileURL)
        // First two bytes of "あ" (E3 81 82): invalid UTF-8 at the very end.
        append(Data([0x7B, 0x22, 0xE3, 0x81]), to: fileURL)

        let scanner = ClaudeMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 10)
    }

    func test_scan_counts_lines_larger_than_read_chunk() {
        let dir = makeTempDir()
        defer { try? FileManager.default.removeItem(at: dir) }

        // A big non-assistant line between two assistant lines, bigger than
        // one read chunk, so line reassembly across chunks is exercised.
        let filler = "{\"type\":\"user\",\"blob\":\"" + String(repeating: "x", count: ClaudeMonthlyScanner.readChunkSize * 2 + 17) + "\"}\n"
        let text = line(id: "msg_1", requestId: "req_1", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
            + filler
            + line(id: "msg_2", requestId: "req_2", timestamp: "2026-12-06T02:10:02.507Z") + "\n"
        let fileURL = dir.appendingPathComponent("a.jsonl")
        write(text, to: fileURL)

        let scanner = ClaudeMonthlyScanner(root: dir)
        XCTAssertEqual(scanner.scan(now: nowInMonth(), calendar: calendar)?.tokens.total, 20)
        XCTAssertEqual(scanner.parsedOffset(for: fileURL), text.utf8.count)
    }
}
