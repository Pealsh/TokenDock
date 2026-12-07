import Foundation
import Security

struct ClaudeCredentials: Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    let accessToken: String
    let expiresAt: Date

    var description: String { "ClaudeCredentials(accessToken: <redacted>, expiresAt: \(expiresAt))" }
    var debugDescription: String { description }
}

enum ClaudeUsageAPIReader {
    static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    // MARK: - Credentials

    private struct KeychainPayload: Decodable {
        let claudeAiOauth: OAuth

        struct OAuth: Decodable {
            let accessToken: String
            let expiresAt: Double
        }
    }

    static func parseCredentials(_ data: Data) -> ClaudeCredentials? {
        guard let payload = try? JSONDecoder().decode(KeychainPayload.self, from: data) else {
            return nil
        }
        guard !payload.claudeAiOauth.accessToken.isEmpty else {
            return nil
        }
        return ClaudeCredentials(
            accessToken: payload.claudeAiOauth.accessToken,
            expiresAt: Date(timeIntervalSince1970: payload.claudeAiOauth.expiresAt / 1000)
        )
    }

    /// Distinguishes "no credentials saved" (expected, until the user logs
    /// in) from any other Keychain failure (e.g. the user denied the
    /// access-to-Keychain dialog), which should back off rather than retry
    /// every minute and re-prompt.
    enum KeychainRead: Equatable {
        case data(Data)
        case notFound
        case failed(OSStatus)
    }

    static func loadCredentials() -> KeychainRead {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        switch status {
        case errSecSuccess:
            guard let data = item as? Data else { return .failed(status) }
            return .data(data)
        case errSecItemNotFound:
            return .notFound
        default:
            return .failed(status)
        }
    }

    // MARK: - Usage response

    private struct Window: Decodable {
        let utilization: Double?
        let utilizationPrecise: Double?
        let resetsAt: String?

        enum CodingKeys: String, CodingKey {
            case utilization
            case utilizationPrecise = "utilization_precise"
            case resetsAt = "resets_at"
        }
    }

    private struct UsagePayload: Decodable {
        let fiveHour: Window?
        let sevenDay: Window?

        enum CodingKeys: String, CodingKey {
            case fiveHour = "five_hour"
            case sevenDay = "seven_day"
        }
    }

    private static func gauge(id: GaugeID, window: Window?, fetchedAt: Date) -> Gauge? {
        guard let window else { return nil }
        guard let used = window.utilizationPrecise ?? window.utilization else { return nil }
        guard let resetsAtString = window.resetsAt, let resetsAt = parseResetsAt(resetsAtString) else {
            return nil
        }
        return Gauge(id: id, usedPercent: used, resetsAt: resetsAt, updatedAt: fetchedAt)
    }

    static func parseUsage(_ data: Data, fetchedAt: Date) -> ReadResult {
        guard let payload = try? JSONDecoder().decode(UsagePayload.self, from: data) else {
            return .corrupt
        }

        var gauges: [Gauge] = []
        if let g = gauge(id: .claude5h, window: payload.fiveHour, fetchedAt: fetchedAt) {
            gauges.append(g)
        }
        if let g = gauge(id: .claudeWeek, window: payload.sevenDay, fetchedAt: fetchedAt) {
            gauges.append(g)
        }

        guard !gauges.isEmpty else { return .corrupt }
        return .gauges(gauges)
    }

    /// Parses an ISO8601 timestamp with sub-millisecond fractional seconds
    /// (e.g. microseconds) and a `+00:00` style offset, which
    /// `ISO8601DateFormatter` cannot parse directly. Truncates the fraction
    /// to milliseconds before parsing.
    static func parseResetsAt(_ string: String) -> Date? {
        guard let dotIndex = string.firstIndex(of: ".") else {
            return isoFormatterNoFraction.date(from: string)
        }

        let afterDot = string.index(after: dotIndex)
        var endIndex = afterDot
        while endIndex < string.endIndex, string[endIndex].isNumber {
            endIndex = string.index(after: endIndex)
        }

        let fraction = String(string[afterDot..<endIndex])
        let milliseconds = String(fraction.prefix(3)).padding(toLength: 3, withPad: "0", startingAt: 0)
        let truncated = String(string[string.startIndex..<afterDot]) + milliseconds + String(string[endIndex...])

        return isoFormatterWithFraction.date(from: truncated)
    }

    private static let isoFormatterNoFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()

    private static let isoFormatterWithFraction: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    // MARK: - Request

    static func makeRequest(token: String) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }

    // MARK: - Read

    /// A Keychain failure other than "not found" (e.g. the user denied the
    /// Keychain access dialog): back off for a while instead of re-polling
    /// (and re-prompting) every minute.
    static let keychainFailureBackoff: TimeInterval = 1800

    /// Cached credentials are reused until this long before they expire;
    /// after that the Keychain is read again (Claude Code may have
    /// refreshed the token by then).
    static let credentialsRefreshMargin: TimeInterval = 60

    /// Reads the usage API. With a `cache`, the Keychain is read only when
    /// there are no cached credentials, they're within
    /// `credentialsRefreshMargin` of expiring, or the last request got a
    /// 401 — not on every poll.
    static func read(
        now: Date,
        credentialsData: () -> KeychainRead = loadCredentials,
        cache: CredentialCache<ClaudeCredentials>? = nil,
        fetch: (URLRequest) async throws -> (Data, HTTPURLResponse)
    ) async -> APIReadResult {
        let credentials: ClaudeCredentials
        if let cached = cache?.value(where: { c, _ in c.expiresAt.timeIntervalSince(now) > credentialsRefreshMargin }) {
            credentials = cached
        } else {
            cache?.clear()
            let data: Data
            switch credentialsData() {
            case .data(let value):
                data = value
            case .notFound:
                return (.missing("Claude Code にログインしてください"), nil, nil)
            case .failed:
                return (.corrupt, keychainFailureBackoff, .keychainDenied)
            }

            guard let parsed = parseCredentials(data) else {
                return (.corrupt, nil, .decode)
            }
            guard parsed.expiresAt > now else {
                return (.corrupt, nil, .expired)
            }
            credentials = parsed
            cache?.store(parsed)
        }

        let request = makeRequest(token: credentials.accessToken)
        do {
            let (body, response) = try await fetch(request)
            guard response.url?.host == endpoint.host else {
                return (.corrupt, nil, .network)
            }
            switch response.statusCode {
            case 200:
                let result = parseUsage(body, fetchedAt: now)
                return (result, nil, result == .corrupt ? .decode : nil)
            case 401:
                // The token was revoked/rotated: read the Keychain again
                // on the next poll.
                cache?.clear()
                return (.corrupt, nil, .http(401))
            case 429:
                // No default here: the caller (`UsageStore`) owns the
                // exponential-backoff base and only takes this value when
                // it's larger than that base.
                let header = response.value(forHTTPHeaderField: "Retry-After")
                let retryAfter = header.flatMap(TimeInterval.init)
                return (.corrupt, retryAfter, .http(429))
            default:
                return (.corrupt, nil, .http(response.statusCode))
            }
        } catch {
            return (.corrupt, nil, .network)
        }
    }
}
