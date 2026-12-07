import Foundation

struct CodexCredentials: Equatable, CustomStringConvertible, CustomDebugStringConvertible {
    let accessToken: String
    let accountId: String

    var description: String { "CodexCredentials(accessToken: <redacted>, accountId: <redacted>)" }
    var debugDescription: String { description }
}

/// Mirrors `ClaudeUsageAPIReader`: reads `~/.codex/auth.json` (read-only,
/// never written, never logged) and polls Codex's usage API directly,
/// instead of relying only on the session-log tail.
enum CodexUsageAPIReader {
    static let endpoint = URL(string: "https://chatgpt.com/backend-api/wham/usage")!

    static let defaultAuthURL: URL = {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")
    }()

    // MARK: - Credentials

    private struct AuthPayload: Decodable {
        let tokens: Tokens?
        let apiKey: String?
        let authMode: String?

        enum CodingKeys: String, CodingKey {
            case tokens
            case apiKey = "OPENAI_API_KEY"
            case authMode = "auth_mode"
        }

        struct Tokens: Decodable {
            let accessToken: String?
            let accountId: String?

            enum CodingKeys: String, CodingKey {
                case accessToken = "access_token"
                case accountId = "account_id"
            }
        }
    }

    static func parseCredentials(_ data: Data) -> CodexCredentials? {
        guard let payload = try? JSONDecoder().decode(AuthPayload.self, from: data) else {
            return nil
        }
        guard let token = payload.tokens?.accessToken, !token.isEmpty,
              let accountId = payload.tokens?.accountId, !accountId.isEmpty else {
            return nil
        }
        return CodexCredentials(accessToken: token, accountId: accountId)
    }

    /// What `auth.json` holds, beyond "valid ChatGPT login tokens".
    enum Auth: Equatable {
        case credentials(CodexCredentials)
        /// Codex is signed in with an OpenAI API key: there is no ChatGPT
        /// account, so no usage API to poll.
        case apiKeyMode
        /// Valid JSON, but no usable ChatGPT tokens and no API key either
        /// (e.g. `{}`, or `tokens` present but missing `account_id`).
        case notLoggedIn
        /// Couldn't even decode as JSON matching `AuthPayload`.
        case malformed
    }

    static func parseAuth(_ data: Data) -> Auth {
        guard let payload = try? JSONDecoder().decode(AuthPayload.self, from: data) else {
            return .malformed
        }
        if let credentials = parseCredentials(data) {
            return .credentials(credentials)
        }
        let hasAPIKey = !(payload.apiKey ?? "").isEmpty
        if payload.tokens == nil, hasAPIKey || payload.authMode == "apikey" {
            return .apiKeyMode
        }
        return .notLoggedIn
    }

    /// Tells "no auth.json" (not logged in) apart from "auth.json exists
    /// but can't be read" (e.g. permissions), which is an error.
    enum AuthFileRead: Equatable {
        case data(Data)
        case notFound
        case unreadable
    }

    static func loadCredentials(url: URL = defaultAuthURL) -> AuthFileRead {
        do {
            return .data(try Data(contentsOf: url))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return .notFound
        } catch {
            return FileManager.default.fileExists(atPath: url.path) ? .unreadable : .notFound
        }
    }

    // MARK: - Usage response

    private struct Window: Decodable {
        let usedPercent: Double?
        let limitWindowSeconds: Double?
        let resetAt: Double?

        enum CodingKeys: String, CodingKey {
            case usedPercent = "used_percent"
            case limitWindowSeconds = "limit_window_seconds"
            case resetAt = "reset_at"
        }
    }

    private struct RateLimit: Decodable {
        let primaryWindow: Window?
        let secondaryWindow: Window?

        enum CodingKeys: String, CodingKey {
            case primaryWindow = "primary_window"
            case secondaryWindow = "secondary_window"
        }
    }

    private struct UsagePayload: Decodable {
        let rateLimit: RateLimit?

        enum CodingKeys: String, CodingKey {
            case rateLimit = "rate_limit"
        }
    }

    private static func gauge(id: GaugeID, window: Window?, fetchedAt: Date) -> Gauge? {
        guard let window else { return nil }
        guard let used = window.usedPercent, let resetAt = window.resetAt else { return nil }
        return Gauge(
            id: id,
            usedPercent: used,
            resetsAt: Date(timeIntervalSince1970: resetAt),
            updatedAt: fetchedAt,
            windowSeconds: window.limitWindowSeconds
        )
    }

    static func parseUsage(_ data: Data, fetchedAt: Date) -> ReadResult {
        guard let payload = try? JSONDecoder().decode(UsagePayload.self, from: data) else {
            return .corrupt
        }

        var gauges: [Gauge] = []
        if let g = gauge(id: .codexPrimary, window: payload.rateLimit?.primaryWindow, fetchedAt: fetchedAt) {
            gauges.append(g)
        }
        if let g = gauge(id: .codexSecondary, window: payload.rateLimit?.secondaryWindow, fetchedAt: fetchedAt) {
            gauges.append(g)
        }

        guard !gauges.isEmpty else { return .corrupt }
        return .gauges(gauges)
    }

    // MARK: - Request

    static func makeRequest(token: String, accountId: String) -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 10)
        request.httpMethod = "GET"
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        request.setValue(accountId, forHTTPHeaderField: "ChatGPT-Account-Id")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        return request
    }

    // MARK: - Read

    static func authModificationDate(url: URL = defaultAuthURL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path))?[.modificationDate] as? Date
    }

    /// Reads the usage API. With a `cache`, auth.json is re-read only when
    /// its modification date changed or the last request got a 401.
    static func read(
        now: Date,
        credentialsData: () -> AuthFileRead = { loadCredentials() },
        modificationDate: () -> Date? = { authModificationDate() },
        cache: CredentialCache<CodexCredentials>? = nil,
        fetch: (URLRequest) async throws -> (Data, HTTPURLResponse)
    ) async -> APIReadResult {
        let mtime = cache == nil ? nil : modificationDate()
        let credentials: CodexCredentials
        if let mtime, let cached = cache?.value(where: { _, stamp in stamp == mtime }) {
            credentials = cached
        } else if let mtime, cache?.isKnownEmpty(at: mtime) == true {
            // Already know this auth.json (by mtime) is API-key mode;
            // nothing changed, so there's nothing to re-read or fetch.
            return (.missing("Codex は API キー利用のため使用量を取得できません"), nil, nil)
        } else {
            cache?.clear()
            let data: Data
            switch credentialsData() {
            case .data(let value):
                data = value
            case .notFound:
                return (.missing("Codex にログインしてください"), nil, nil)
            case .unreadable:
                return (.corrupt, nil, .unreadable)
            }

            switch parseAuth(data) {
            case .credentials(let value):
                credentials = value
                if let mtime { cache?.store(value, stamp: mtime) }
            case .apiKeyMode:
                if let mtime { cache?.recordEmpty(at: mtime) }
                return (.missing("Codex は API キー利用のため使用量を取得できません"), nil, nil)
            case .notLoggedIn:
                return (.missing("Codex にログインしてください"), nil, nil)
            case .malformed:
                return (.corrupt, nil, .decode)
            }
        }

        let request = makeRequest(token: credentials.accessToken, accountId: credentials.accountId)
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
