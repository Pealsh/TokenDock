import Foundation

/// This month's Claude Code token usage, plus when it was last scanned.
struct MonthlyUsage: Equatable {
    let tokens: TokenCount
    let updatedAt: Date
}

/// Scans `~/.claude/projects/**/*.jsonl` (including `subagents/`
/// subfolders) for this calendar month's Claude Code token usage.
///
/// The logs are append-only, so each file is read incrementally: the
/// cache remembers how far a file has been parsed (up to its last `\n`)
/// and the next scan reads only the bytes after that. A file that shrank
/// or whose modification date went backwards is re-read from the start.
/// Files are read in fixed-size chunks, so memory stays bounded even for
/// multi-hundred-MB session logs.
///
/// Not main-actor: `UsageStore` runs it off the main thread via
/// `Task.detached`. Its file cache is only safe under serial calls —
/// `UsageStore` guarantees `scan` is never invoked concurrently with
/// itself.
final class ClaudeMonthlyScanner {
    static let defaultRoot: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".claude/projects")
    }()

    /// Bytes read from disk per `FileHandle.read` call.
    static let readChunkSize = 4 << 20

    private struct CacheEntry {
        var size: Int
        var modificationDate: Date
        /// Bytes consumed so far: everything up to and including the last
        /// `\n` seen. A trailing partial line lies beyond this offset and
        /// is re-read once it is completed.
        var parsedOffset: Int
        var usage: [String: TokenCount]
    }

    private let root: URL
    /// Keyed by the file's symlink-resolved path.
    private var fileCache: [String: CacheEntry] = [:]
    private var cachedMonth: DateInterval?

    /// Bytes read from disk during the most recent `scan` (for tests and
    /// diagnostics).
    private(set) var lastScanBytesRead = 0

    init(root: URL = ClaudeMonthlyScanner.defaultRoot) {
        self.root = root
    }

    /// How far `url` has been parsed, or `nil` if it isn't cached.
    func parsedOffset(for url: URL) -> Int? {
        fileCache[Self.cacheKey(url)]?.parsedOffset
    }

    /// Parses one `.jsonl` file's contents, returning a dictionary of
    /// `"\(message.id)|\(requestId)"` -> `TokenCount` for every assistant
    /// line with a `usage` object whose `timestamp` falls inside `month`
    /// (interpreted in the local calendar). Non-assistant lines, lines
    /// without `usage`, and malformed lines are ignored.
    static func parse(_ text: String, month: DateInterval) -> [String: TokenCount] {
        var result: [String: TokenCount] = [:]
        var data = Data(text.utf8)
        data.append(newline)
        _ = parseCompleteLines(data, month: month, into: &result)
        return result
    }

    /// Scans the whole root for this month's usage. Returns `nil` only
    /// when there are no `.jsonl` files at all (not merely none this
    /// month).
    func scan(now: Date, calendar: Calendar = .current) -> MonthlyUsage? {
        guard let month = calendar.dateInterval(of: .month, for: now) else { return nil }

        if cachedMonth != month {
            fileCache.removeAll()
            cachedMonth = month
        }

        lastScanBytesRead = 0

        guard let files = jsonlFiles() else { return nil }
        if files.isEmpty { return nil }

        var merged: [String: TokenCount] = [:]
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
                    merged.merge(entry.usage) { current, _ in current }
                    continue
                }
            } else {
                // New file, or it shrank / went back in time: start over.
                entry = CacheEntry(size: 0, modificationDate: modificationDate, parsedOffset: 0, usage: [:])
            }

            guard let consumed = readNewLines(of: fileURL, from: entry.parsedOffset, upTo: size, month: month, into: &entry.usage) else {
                fileCache[key] = nil
                continue
            }
            entry.parsedOffset += consumed
            entry.size = size
            entry.modificationDate = modificationDate
            fileCache[key] = entry

            merged.merge(entry.usage) { current, _ in current }
        }

        // Forget files that disappeared or fell out of the month.
        fileCache = fileCache.filter { seen.contains($0.key) }

        let total = merged.values.reduce(TokenCount()) { $0 + $1 }
        return MonthlyUsage(tokens: total, updatedAt: now)
    }

    // MARK: - Reading

    /// Reads `url` from `offset` up to `end` in chunks and parses every
    /// complete line. Returns the number of bytes consumed (through the
    /// last `\n`), or `nil` if the file can't be read.
    private func readNewLines(of url: URL, from offset: Int, upTo end: Int, month: DateInterval, into usage: inout [String: TokenCount]) -> Int? {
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
            // FileHandle hands back autoreleased buffers; drain them per
            // chunk so a large file doesn't pile them up.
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
                let used = Self.parseCompleteLines(pending, month: month, into: &usage)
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
    private static let assistantMarker = Array(#""type":"assistant""#.utf8)
    private static let usageMarker = Array(#""usage""#.utf8)
    private static let decoder = JSONDecoder()

    /// Parses every `\n`-terminated line in `data`, merging matches into
    /// `result`. Returns the number of bytes consumed (through the last
    /// `\n`); bytes after it are an incomplete line and are left alone.
    private static func parseCompleteLines(_ data: Data, month: DateInterval, into result: inout [String: TokenCount]) -> Int {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> Int in
            guard let base = raw.baseAddress, raw.count > 0 else { return 0 }
            var lineStart = 0
            while lineStart < raw.count {
                guard let found = memchr(base + lineStart, Int32(newline), raw.count - lineStart) else { break }
                let lineEnd = base.distance(to: UnsafeRawPointer(found))
                let length = lineEnd - lineStart
                let line = base + lineStart
                // Cheap byte-level pre-filter before paying for JSON decoding.
                if length > 0,
                   contains(line, length, assistantMarker),
                   contains(line, length, usageMarker) {
                    let lineData = Data(bytes: line, count: length)
                    if let (key, count) = decodeUsage(lineData, month: month) {
                        result[key] = count
                    }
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

    private static func decodeUsage(_ data: Data, month: DateInterval) -> (String, TokenCount)? {
        guard let entry = try? decoder.decode(LogLine.self, from: data) else { return nil }
        guard entry.type == "assistant" else { return nil }
        guard let message = entry.message, let usage = message.usage else { return nil }
        guard let requestId = entry.requestId, let messageId = message.id else { return nil }
        guard let timestampString = entry.timestamp, let timestamp = parseTimestamp(timestampString) else { return nil }
        guard month.contains(timestamp) else { return nil }

        let count = TokenCount(
            input: usage.inputTokens ?? 0,
            output: usage.outputTokens ?? 0,
            cacheCreation: usage.cacheCreationInputTokens ?? 0,
            cacheRead: usage.cacheReadInputTokens ?? 0
        )
        return ("\(messageId)|\(requestId)", count)
    }

    // MARK: - Files

    private static func cacheKey(_ url: URL) -> String {
        url.resolvingSymlinksInPath().path
    }

    /// `nil` when the root itself can't be enumerated; `[]` when it
    /// exists but has no `.jsonl` files anywhere under it.
    private func jsonlFiles() -> [URL]? {
        guard let enumerator = FileManager.default.enumerator(
            at: root,
            includingPropertiesForKeys: [.isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return FileManager.default.fileExists(atPath: root.path) ? [] : nil
        }

        var result: [URL] = []
        for case let url as URL in enumerator where url.pathExtension == "jsonl" {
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

/// Minimal decodable shape of a Claude Code log line. Unknown keys are
/// ignored by default (`Decodable` only looks at the keys it names).
private struct LogLine: Decodable {
    let type: String?
    let requestId: String?
    let timestamp: String?
    let message: Message?

    struct Message: Decodable {
        let id: String?
        let usage: Usage?
    }

    struct Usage: Decodable {
        let inputTokens: Int?
        let outputTokens: Int?
        let cacheCreationInputTokens: Int?
        let cacheReadInputTokens: Int?

        enum CodingKeys: String, CodingKey {
            case inputTokens = "input_tokens"
            case outputTokens = "output_tokens"
            case cacheCreationInputTokens = "cache_creation_input_tokens"
            case cacheReadInputTokens = "cache_read_input_tokens"
        }
    }
}
