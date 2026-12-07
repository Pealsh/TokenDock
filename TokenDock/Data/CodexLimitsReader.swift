import Foundation

enum CodexLimitsReader {
    static let defaultRoot: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/sessions")
    }()

    private struct Window: Decodable {
        let usedPercent: Double
        let windowMinutes: Int?
        let resetsAt: Int

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent"
            case windowMinutes = "window_minutes"
            case resetsAt = "resets_at"
        }
    }

    private struct RateLimits: Decodable {
        let primary: Window?
        let secondary: Window?
    }

    private struct Payload: Decodable {
        let type: String?
        let rateLimits: RateLimits?

        enum CodingKeys: String, CodingKey {
            case type
            case rateLimits = "rate_limits"
        }
    }

    private struct Line: Decodable {
        let payload: Payload?
    }

    static func parse(jsonl: String, updatedAt: Date) -> ReadResult {
        let lines = jsonl.split(separator: "\n", omittingEmptySubsequences: true)

        for lineSubstring in lines.reversed() {
            let line = String(lineSubstring)
            guard line.contains("rate_limits") else { continue }
            guard let data = line.data(using: .utf8) else { continue }
            guard let decoded = try? JSONDecoder().decode(Line.self, from: data) else { continue }
            guard let rateLimits = decoded.payload?.rateLimits else { continue }
            guard let primary = rateLimits.primary else { continue }

            var gauges: [Gauge] = []
            gauges.append(Gauge(
                id: .codexPrimary,
                usedPercent: primary.usedPercent,
                resetsAt: Date(timeIntervalSince1970: TimeInterval(primary.resetsAt)),
                updatedAt: updatedAt,
                windowSeconds: primary.windowMinutes.map { TimeInterval($0) * 60 }
            ))
            if let secondary = rateLimits.secondary {
                gauges.append(Gauge(
                    id: .codexSecondary,
                    usedPercent: secondary.usedPercent,
                    resetsAt: Date(timeIntervalSince1970: TimeInterval(secondary.resetsAt)),
                    updatedAt: updatedAt,
                    windowSeconds: secondary.windowMinutes.map { TimeInterval($0) * 60 }
                ))
            }
            return .gauges(gauges)
        }

        // A log exists but its tail has no usable rate_limits line (e.g. a
        // session that just started): keep the previous value rather than
        // claiming Codex was never run. `read` returns `.missing` only when
        // there is no log at all.
        return .corrupt
    }

    static func latestLog(in root: URL) -> URL? {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: root,
            includingPropertiesForKeys: [.contentModificationDateKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        var best: (url: URL, date: Date)?
        for item in enumerator {
            guard let url = item as? URL else { continue }
            guard url.lastPathComponent.hasPrefix("rollout-"), url.pathExtension == "jsonl" else { continue }
            guard let values = try? url.resourceValues(forKeys: [.contentModificationDateKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let date = values.contentModificationDate else { continue }

            if best == nil || date > best!.date {
                best = (url, date)
            }
        }
        return best?.url
    }

    static func tail(of url: URL, maxBytes: Int = 256 * 1024) -> String {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return "" }
        defer { try? handle.close() }

        guard let fileSize = try? handle.seekToEnd() else { return "" }

        if fileSize <= UInt64(maxBytes) {
            guard let data = try? Data(contentsOf: url) else { return "" }
            return String(decoding: data, as: UTF8.self)
        }

        let offset = fileSize - UInt64(maxBytes)
        guard (try? handle.seek(toOffset: offset)) != nil else { return "" }
        guard let data = try? handle.readToEnd() else { return "" }

        let text = String(decoding: data, as: UTF8.self)
        if let newlineIndex = text.firstIndex(of: "\n") {
            return String(text[text.index(after: newlineIndex)...])
        }
        return text
    }

    static func read(root: URL = defaultRoot) -> ReadResult {
        guard FileManager.default.fileExists(atPath: root.path) else {
            return .missing("Codex を1回起動してください")
        }
        guard let logURL = latestLog(in: root) else {
            return .missing("Codex を1回起動してください")
        }

        let mtime = (try? FileManager.default.attributesOfItem(atPath: logURL.path)[.modificationDate] as? Date) ?? nil
        let updatedAt = mtime ?? Date()

        let content = tail(of: logURL)
        return parse(jsonl: content, updatedAt: updatedAt)
    }
}
