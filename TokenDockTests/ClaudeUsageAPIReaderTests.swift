import XCTest
@testable import TokenDock

final class ClaudeUsageAPIReaderTests: XCTestCase {

    // MARK: - parseCredentials

    func test_parseCredentials_ok() {
        let json = """
        {"claudeAiOauth":{"accessToken":"fake-token-abc","refreshToken":"fake-refresh","expiresAt":1796600000000,"scopes":["user:inference"],"subscriptionType":"pro","rateLimitTier":"default","refreshTokenExpiresAt":1800000000000}}
        """
        let credentials = ClaudeUsageAPIReader.parseCredentials(Data(json.utf8))

        XCTAssertEqual(credentials, ClaudeCredentials(
            accessToken: "fake-token-abc",
            expiresAt: Date(timeIntervalSince1970: 1796600000000 / 1000)
        ))
    }

    func test_parseCredentials_missing_token() {
        let json = """
        {"claudeAiOauth":{"expiresAt":1796600000000}}
        """
        XCTAssertNil(ClaudeUsageAPIReader.parseCredentials(Data(json.utf8)))
    }

    func test_parseCredentials_malformed() {
        XCTAssertNil(ClaudeUsageAPIReader.parseCredentials(Data("not json".utf8)))
    }

    // MARK: - parseUsage

    static let sampleJSON = """
    {"five_hour":{"utilization":71.0,"utilization_precise":70.2,"resets_at":"2026-12-06T11:30:00.419644+00:00","limit_dollars":null,"used_dollars":null,"remaining_dollars":null,"locked_reason":null},"seven_day":{"utilization":64.0,"utilization_precise":63.5,"resets_at":"2026-12-11T08:00:00.419671+00:00","limit_dollars":null,"used_dollars":null,"remaining_dollars":null,"locked_reason":null},"seven_day_oauth_apps":null,"seven_day_opus":null,"seven_day_sonnet":null,"extra_usage":{"is_enabled":false},"limits":[]}
    """

    private func expectedDate(year: Int, month: Int, day: Int, hour: Int, minute: Int, second: Int, millis: Int) -> Date {
        var components = DateComponents()
        components.year = year
        components.month = month
        components.day = day
        components.hour = hour
        components.minute = minute
        components.second = second
        components.timeZone = TimeZone(identifier: "UTC")
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let base = calendar.date(from: components)!
        return base.addingTimeInterval(Double(millis) / 1000)
    }

    private func assertDatesEqual(_ lhs: Date?, _ rhs: Date, file: StaticString = #filePath, line: UInt = #line) {
        guard let lhs else {
            XCTFail("expected a date, got nil", file: file, line: line)
            return
        }
        XCTAssertEqual(lhs.timeIntervalSince1970, rhs.timeIntervalSince1970, accuracy: 0.001, file: file, line: line)
    }

    func test_parseUsage_sample() {
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let result = ClaudeUsageAPIReader.parseUsage(Data(Self.sampleJSON.utf8), fetchedAt: fetchedAt)

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 2)

        XCTAssertEqual(gauges[0].id, .claude5h)
        XCTAssertEqual(gauges[0].usedPercent, 70.2)
        assertDatesEqual(gauges[0].resetsAt, expectedDate(year: 2026, month: 12, day: 6, hour: 11, minute: 30, second: 0, millis: 419))
        XCTAssertEqual(gauges[0].updatedAt, fetchedAt)

        XCTAssertEqual(gauges[1].id, .claudeWeek)
        XCTAssertEqual(gauges[1].usedPercent, 63.5)
        assertDatesEqual(gauges[1].resetsAt, expectedDate(year: 2026, month: 12, day: 11, hour: 8, minute: 0, second: 0, millis: 419))
        XCTAssertEqual(gauges[1].updatedAt, fetchedAt)
    }

    func test_parseUsage_seven_day_null() {
        let json = """
        {"five_hour":{"utilization":71.0,"utilization_precise":70.2,"resets_at":"2026-12-06T11:30:00.419644+00:00"},"seven_day":null}
        """
        let result = ClaudeUsageAPIReader.parseUsage(Data(json.utf8), fetchedAt: Date())

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].id, .claude5h)
    }

    func test_parseUsage_both_null_is_corrupt() {
        let json = """
        {"five_hour":null,"seven_day":null}
        """
        let result = ClaudeUsageAPIReader.parseUsage(Data(json.utf8), fetchedAt: Date())
        XCTAssertEqual(result, .corrupt)
    }

    func test_parseUsage_garbage_is_corrupt() {
        let result = ClaudeUsageAPIReader.parseUsage(Data("not json".utf8), fetchedAt: Date())
        XCTAssertEqual(result, .corrupt)
    }

    // MARK: - parseResetsAt

    func test_parseResetsAt_sample_one() {
        let date = ClaudeUsageAPIReader.parseResetsAt("2026-12-06T11:30:00.419644+00:00")
        assertDatesEqual(date, expectedDate(year: 2026, month: 12, day: 6, hour: 11, minute: 30, second: 0, millis: 419))
    }

    func test_parseResetsAt_sample_two() {
        let date = ClaudeUsageAPIReader.parseResetsAt("2026-12-11T08:00:00.419671+00:00")
        assertDatesEqual(date, expectedDate(year: 2026, month: 12, day: 11, hour: 8, minute: 0, second: 0, millis: 419))
    }

    // MARK: - makeRequest

    func test_makeRequest_headers() {
        let request = ClaudeUsageAPIReader.makeRequest(token: "fake-token-xyz")

        XCTAssertEqual(request.url, ClaudeUsageAPIReader.endpoint)
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake-token-xyz")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "oauth-2025-04-20")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Content-Type"), "application/json")
        XCTAssertEqual(request.timeoutInterval, 10)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
    }

    // MARK: - read

    private func credentialsJSON(accessToken: String = "fake-token", expiresAtMillis: Double) -> Data {
        Data("""
        {"claudeAiOauth":{"accessToken":"\(accessToken)","refreshToken":"r","expiresAt":\(expiresAtMillis)}}
        """.utf8)
    }

    func test_read_no_keychain_data_is_missing() async {
        var fetchCalled = false
        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: Date(timeIntervalSince1970: 1_800_000_000),
            credentialsData: { .notFound },
            fetch: { _ in
                fetchCalled = true
                throw URLError(.badURL)
            }
        )

        XCTAssertEqual(result, .missing("Claude Code にログインしてください"))
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, nil)
        XCTAssertFalse(fetchCalled)
    }

    func test_read_expired_credentials_is_corrupt_and_does_not_fetch() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        var fetchCalled = false
        let data = credentialsJSON(expiresAtMillis: (now.timeIntervalSince1970 - 10) * 1000)

        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: now,
            credentialsData: { .data(data) },
            fetch: { _ in
                fetchCalled = true
                throw URLError(.badURL)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .expired)
        XCTAssertFalse(fetchCalled)
    }

    func test_read_200_returns_gauges() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = credentialsJSON(expiresAtMillis: (now.timeIntervalSince1970 + 3600) * 1000)

        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: now,
            credentialsData: { .data(data) },
            fetch: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(Self.sampleJSON.utf8), response)
            }
        )

        guard case .gauges = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, nil)
    }

    func test_read_401_is_corrupt() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = credentialsJSON(expiresAtMillis: (now.timeIntervalSince1970 + 3600) * 1000)

        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: now,
            credentialsData: { .data(data) },
            fetch: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 401, httpVersion: nil, headerFields: nil)!
                return (Data(), response)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .http(401))
    }

    func test_read_429_with_retry_after_header() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = credentialsJSON(expiresAtMillis: (now.timeIntervalSince1970 + 3600) * 1000)

        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: now,
            credentialsData: { .data(data) },
            fetch: { request in
                let response = HTTPURLResponse(
                    url: request.url!,
                    statusCode: 429,
                    httpVersion: nil,
                    headerFields: ["Retry-After": "120"]
                )!
                return (Data(), response)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertEqual(retryAfter, 120)
        XCTAssertEqual(failure, .http(429))
    }

    func test_read_429_without_retry_after_header_has_no_retryAfter() async {
        // The reader no longer defaults Retry-After to 300: the caller
        // (UsageStore) owns the exponential-backoff base now.
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = credentialsJSON(expiresAtMillis: (now.timeIntervalSince1970 + 3600) * 1000)

        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: now,
            credentialsData: { .data(data) },
            fetch: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: nil)!
                return (Data(), response)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .http(429))
    }

    func test_read_thrown_error_is_corrupt() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = credentialsJSON(expiresAtMillis: (now.timeIntervalSince1970 + 3600) * 1000)

        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: now,
            credentialsData: { .data(data) },
            fetch: { _ in
                throw URLError(.timedOut)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .network)
    }

    // MARK: - Keychain failure (not "not found")

    func test_read_keychain_failed_is_corrupt_with_long_backoff_and_does_not_fetch() async {
        var fetchCalled = false
        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: Date(timeIntervalSince1970: 1_800_000_000),
            credentialsData: { .failed(errSecAuthFailed) },
            fetch: { _ in
                fetchCalled = true
                throw URLError(.badURL)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertEqual(retryAfter, ClaudeUsageAPIReader.keychainFailureBackoff)
        XCTAssertEqual(failure, .keychainDenied)
        XCTAssertFalse(fetchCalled)
    }

    // MARK: - Host mismatch (defense against a followed redirect)

    func test_read_response_host_mismatch_is_corrupt() async {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let data = credentialsJSON(expiresAtMillis: (now.timeIntervalSince1970 + 3600) * 1000)

        let (result, retryAfter, failure) = await ClaudeUsageAPIReader.read(
            now: now,
            credentialsData: { .data(data) },
            fetch: { request in
                let evilURL = URL(string: "https://evil.example.com/usage")!
                let response = HTTPURLResponse(url: evilURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(Self.sampleJSON.utf8), response)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .network)
    }
}
