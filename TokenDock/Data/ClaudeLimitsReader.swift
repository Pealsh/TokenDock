import Foundation

enum ClaudeLimitsReader {
    static let defaultURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/TokenDock/claude-limits.json")
    }()

    private struct Window: Decodable {
        let usedPercentage: Double
        let resetsAt: Int

        enum CodingKeys: String, CodingKey {
            case usedPercentage = "used_percentage"
            case resetsAt = "resets_at"
        }
    }

    private struct RateLimits: Decodable {
        let fiveHour: Window?
        let sevenDay: Window?

        enum CodingKeys: String, CodingKey {
            case fiveHour = "five_hour"
            case sevenDay = "seven_day"
        }
    }

    private struct Payload: Decodable {
        let rateLimits: RateLimits?
        let updatedAt: Double?

        enum CodingKeys: String, CodingKey {
            case rateLimits = "rate_limits"
            case updatedAt = "updated_at"
        }
    }

    static func parse(_ data: Data) -> ReadResult {
        let payload: Payload
        do {
            payload = try JSONDecoder().decode(Payload.self, from: data)
        } catch {
            return .corrupt
        }

        guard let rateLimits = payload.rateLimits else {
            return .missing("プラン上限のデータがありません")
        }

        guard let updatedAt = payload.updatedAt else {
            return .corrupt
        }

        let updatedDate = Date(timeIntervalSince1970: updatedAt)

        var gauges: [Gauge] = []
        if let fiveHour = rateLimits.fiveHour {
            gauges.append(Gauge(
                id: .claude5h,
                usedPercent: fiveHour.usedPercentage,
                resetsAt: Date(timeIntervalSince1970: TimeInterval(fiveHour.resetsAt)),
                updatedAt: updatedDate
            ))
        }
        if let sevenDay = rateLimits.sevenDay {
            gauges.append(Gauge(
                id: .claudeWeek,
                usedPercent: sevenDay.usedPercentage,
                resetsAt: Date(timeIntervalSince1970: TimeInterval(sevenDay.resetsAt)),
                updatedAt: updatedDate
            ))
        }

        guard !gauges.isEmpty else {
            return .missing("プラン上限のデータがありません")
        }

        return .gauges(gauges)
    }

    static func read(from url: URL = defaultURL) -> ReadResult {
        guard FileManager.default.fileExists(atPath: url.path) else {
            return .missing("Claude Code を1回起動してください")
        }
        guard let data = try? Data(contentsOf: url) else {
            return .corrupt
        }
        return parse(data)
    }
}
