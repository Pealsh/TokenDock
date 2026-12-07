import Foundation

/// Scans `~/.codex/sessions/**/rollout-*.jsonl` for this calendar month's
/// Codex token usage.
///
/// Unlike Claude Code's logs (one usage delta per assistant line), Codex's
/// `token_count` lines each carry the *cumulative* total for the whole
/// session so far (`info.total_token_usage`). So a session's contribution
/// to "this month" is: its last cumulative total seen within the month,
/// minus its last cumulative total seen before the month started (or zero,
/// if the session started this month). `info` is `null` on some
/// `token_count` lines; those are skipped.
///
/// Reading is incremental and append-only, mirroring
/// `ClaudeMonthlyScanner`: each file remembers how far it's been parsed,
/// and only the bytes after that are read on the next scan. A file that
/// shrank or went backwards in modification time is re-read from the
/// start, since the cumulative baseline it established may no longer
/// hold.
///
/// Not main-actor: driven off the main thread via `Task.detached` by
/// `UsageStore`, which guarantees `scan` is never invoked concurrently with
/// itself.
final class CodexMonthlyScanner {
    static let defaultRoot: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions")
    }()

    static let readChunkSize = 4 << 20

    private struct CacheEntry {
        var size: Int
        var modificationDate: Date
        var parsedOffset: Int
        /// Last cumulative total seen before the month started. `nil` if
        /// none has been seen (the session started this month, or later).
        var baseline: CodexTokenCount?
        /// Last cumulative total seen within the month. `nil` if the
        /// session hasn't logged anything this month (yet).
        var lastInMonth: CodexTokenCount?
    }

    private let root: URL
    private var fileCache: [String: CacheEntry] = [:]
    private var cachedMonth: DateInterval?

    private(set) var lastScanBytesRead = 0

    init(root: URL = CodexMonthlyScanner.defaultRoot) {
        self.root = root
    }

    func parsedOffset(for url: URL) -> Int? {
        fileCache[Self.cacheKey(url)]?.parsedOffset
    }

    /// Parses one file's `token_count` lines into `(baseline, lastInMonth)`
    /// for callers that don't need incremental caching (mainly tests).
    static func parse(_ text: String, month: DateInterval) -> (baseline: CodexTokenCount?, lastInMonth: CodexTokenCount?) {
        var baseline: CodexTokenCount?
        var lastInMonth: CodexTokenCount?
        var data = Data(text.utf8)
        data.append(newline)
        _ = parseCompleteLines(data, month: month, baseline: &baseline, lastInMonth: &lastInMonth)
        return (baseline, lastInMonth)
    }

    func scan(now: Date, calendar: Calendar = .current) -> CodexMonthlyUsage? {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return nil }

        if cachedMonth != month {
            fileCache.removeAll()
            cachedMonth = month
        }

        lastScanBytesRead = 0

        guard let files = jsonlFiles() else { return nil }
        if files.isEmpty { return nil }

        var total = CodexTokenCount()
        var seen = Set<String>()

        for fileURL in files {
            let key = Self.cacheKey(fileURL)
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: fileURL.path) else { continue }
            guard let modificationDate = attributes[.modificationDate] as? Date else { continue }
            guard modificationDate >= month.start else { continue }
            let size = (attributes[.size] as? Int) ?? 0
            seen.insert(key)

            var entry: CacheEntry
            if let cached = fileCache[key],
               size >= cached.size,
               modificationDate >= cached.modificationDate {
                entry = cached
                if size == cached.size && modificationDate == cached.modificationDate {
                    total = total + Self.contribution(entry)
                    continue
                }
            } else {
                entry = CacheEntry(size: 0, modificationDate: modificationDate, parsedOffset: 0, baseline: nil, lastInMonth: nil)
            }

            guard let consumed = readNewLines(of: fileURL, from: entry.parsedOffset, upTo: size, month: month, entry: &entry) else {
                fileCache[key] = nil
                continue
            }
            entry.parsedOffset += consumed
            entry.size = size
            entry.modificationDate = modificationDate
            fileCache[key] = entry

            total = total + Self.contribution(entry)
        }

        fileCache = fileCache.filter { seen.contains($0.key) }

        return CodexMonthlyUsage(tokens: total, updatedAt: now)
    }

    /// A session's contribution to this month: zero unless it has logged
    /// something this month, in which case it's that minus the baseline
    /// established before the month started (or zero, if none). Clamped at
    /// zero per field, so a session whose cumulative counter went backwards
    /// never subtracts from the month.
    private static func contribution(_ entry: CacheEntry) -> CodexTokenCount {
        guard let lastInMonth = entry.lastInMonth else { return CodexTokenCount() }
        return (lastInMonth - (entry.baseline ?? CodexTokenCount())).clampedAtZero
    }

    // MARK: - Reading

    private func readNewLines(of url: URL, from offset: Int, upTo end: Int, month: DateInterval, entry: inout CacheEntry) -> Int? {
        guard end > offset else { return 0 }
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }

        do {
            try handle.seek(toOffset: UInt64(offset))
        } catch {
            return nil
        }

        var position = offset
        var consumed = 0
        var pending = Data()
        var failed = false

        while position < end && !failed {
            let reachedEOF: Bool = autoreleasepool {
                let wanted = min(Self.readChunkSize, end - position)
                let chunk: Data
                do {
                    guard let read = try handle.read(upToCount: wanted), !read.isEmpty else { return true }
                    chunk = read
                } catch {
                    failed = true
                    return true
                }
                position += chunk.count
                lastScanBytesRead += chunk.count

                pending.append(chunk)
                let used = Self.parseCompleteLines(pending, month: month, baseline: &entry.baseline, lastInMonth: &entry.lastInMonth)
                if used > 0 {
                    consumed += used
                    pending.removeSubrange(pending.startIndex..<(pending.startIndex + used))
                }
                return false
            }
            if reachedEOF { break }
        }

        return failed ? nil : consumed
    }

    private static let newline = UInt8(ascii: "\n")
    private static let tokenCountMarker = Array(#""token_count""#.utf8)
    private static let totalUsageMarker = Array(#""total_token_usage""#.utf8)
    private static let decoder = JSONDecoder()

    private static func parseCompleteLines(_ data: Data, month: DateInterval, baseline: inout CodexTokenCount?, lastInMonth: inout CodexTokenCount?) -> Int {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
            guard let base = raw.baseAddress, raw.count > 0 else { return 0 }
            var lineStart = 0
            while lineStart < raw.count {
                guard let found = memchr(base + lineStart, Int32(newline), raw.count - lineStart) else { break }
                let lineEnd = base.distance(to: UnsafeRawPointer(found))
                let length = lineEnd - lineStart
                let line = base + lineStart
                // Cheap byte-level pre-filter before paying for JSON
                // decoding: most lines (messages, tool calls) aren't
                // token counts.
                if length > 0,
                   contains(line, length, tokenCountMarker),
                   contains(line, length, totalUsageMarker) {
                    let lineData = Data(bytes: line, count: length)
                    apply(lineData, month: month, baseline: &baseline, lastInMonth: &lastInMonth)
                }
                lineStart = lineEnd + 1
            }
            return lineStart
        }
    }

    private static func contains(_ bytes: UnsafeRawPointer, _ count: Int, _ needle: [UInt8]) -> Bool {
        needle.withUnsafeBytes { needleRaw in
            memmem(bytes, count, needleRaw.baseAddress, needleRaw.count) != nil
        }
    }

    private static func apply(_ lineData: Data, month: DateInterval, baseline: inout CodexTokenCount?, lastInMonth: inout CodexTokenCount?) {
        guard let line = try? decoder.decode(Line.self, from: lineData) else { return }
        guard line.payload?.type == "token_count" else { return }
        guard let usage = line.payload?.info?.totalTokenUsage else { return }
        guard let timestampString = line.timestamp, let timestamp = parseTimestamp(timestampString) else { return }

        let count = CodexTokenCount(
            input: usage.inputTokens ?? 0,
            cached: usage.cachedInputTokens ?? 0,
            output: usage.outputTokens ?? 0,
            total: usage.totalTokens ?? 0
        )

        if timestamp < month.start {
            baseline = count
        } else if month.contains(timestamp) {
            lastInMonth = count
        }
    }

    // MARK: - Files

    private static func cacheKey(_ url: URL) -> String {
        url.resolvingSymlinksInPath().path
    }

    private func jsonlFiles() -> [URL]? {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return FileManager.default.fileExists(atPath: root.path) ? [] : nil
        }

        var result: [URL] = []
        for case let url as URL in enumerator
        where url.lastPathComponent.hasPrefix("rollout-") && url.pathExtension == "jsonl" {
            result.append(url)
        }
        return result
    }

    // MARK: - Timestamps

    private static let fractionalFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static let wholeSecondFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static func parseTimestamp(_ string: String) -> Date? {
        fractionalFormatter.date(from: string) ?? wholeSecondFormatter.date(from: string)
    }
}

private struct Line: Decodable {
    let timestamp: String?
    let payload: Payload?

    struct Payload: Decodable {
        let type: String?
        let info: Info?

        struct Info: Decodable {
            let totalTokenUsage: Usage?

            enum CodingKeys: String, CodingKey {
                case totalTokenUsage = "total_token_usage"
            }

            struct Usage: Decodable {
                let inputTokens: Int?
                let cachedInputTokens: Int?
                let outputTokens: Int?
                let totalTokens: Int?

                enum CodingKeys: String, CodingKey {
                    case inputTokens = "input_tokens"
                    case cachedInputTokens = "cached_input_tokens"
                    case outputTokens = "output_tokens"
                    case totalTokens = "total_tokens"
                }
            }
        }
    }
}
