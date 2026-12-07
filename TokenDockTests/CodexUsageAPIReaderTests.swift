import XCTest
@testable import TokenDock

final class CodexUsageAPIReaderTests: XCTestCase {

    // MARK: - parseCredentials

    func test_parseCredentials_ok() {
        let json = """
        {"auth_mode":"chatgpt","OPENAI_API_KEY":null,"tokens":{"access_token":"fake-access","account_id":"fake-account","id_token":"fake-id","refresh_token":"fake-refresh"},"last_refresh":"2026-12-05T00:00:00Z"}
        """
        let credentials = CodexUsageAPIReader.parseCredentials(Data(json.utf8))

        XCTAssertEqual(credentials, CodexCredentials(accessToken: "fake-access", accountId: "fake-account"))
    }

    func test_parseCredentials_missing_token() {
        let json = """
        {"tokens":{"account_id":"fake-account"}}
        """
        XCTAssertNil(CodexUsageAPIReader.parseCredentials(Data(json.utf8)))
    }

    func test_parseCredentials_malformed() {
        XCTAssertNil(CodexUsageAPIReader.parseCredentials(Data("not json".utf8)))
    }

    // MARK: - parseUsage

    static let sampleJSON = """
    {"plan_type":"free","rate_limit":{"allowed":true,"limit_reached":false,"primary_window":{"used_percent":6,"limit_window_seconds":2592000,"reset_after_seconds":1000510,"reset_at":1797549005},"secondary_window":null},"code_review_rate_limit":null,"additional_rate_limits":null,"credits":{"has_credits":false,"unlimited":false},"rate_limit_reached_type":null}
    """

    func test_parseUsage_sample() {
        let fetchedAt = Date(timeIntervalSince1970: 1_800_000_000)
        let result = CodexUsageAPIReader.parseUsage(Data(Self.sampleJSON.utf8), fetchedAt: fetchedAt)

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
        XCTAssertEqual(gauges[0].id, .codexPrimary)
        XCTAssertEqual(gauges[0].usedPercent, 6)
        XCTAssertEqual(gauges[0].resetsAt, Date(timeIntervalSince1970: 1797549005))
        XCTAssertEqual(gauges[0].windowSeconds, 2_592_000)
        XCTAssertEqual(gauges[0].updatedAt, fetchedAt)
    }

    func test_parseUsage_with_secondary() {
        let json = """
        {"rate_limit":{"primary_window":{"used_percent":6,"limit_window_seconds":2592000,"reset_at":1797549005},"secondary_window":{"used_percent":12,"limit_window_seconds":604800,"reset_at":1797600000}}}
        """
        let result = CodexUsageAPIReader.parseUsage(Data(json.utf8), fetchedAt: Date())

        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 2)
        XCTAssertEqual(gauges[0].id, .codexPrimary)
        XCTAssertEqual(gauges[1].id, .codexSecondary)
        XCTAssertEqual(gauges[1].windowSeconds, 604_800)
    }

    func test_parseUsage_secondary_null_is_single_gauge() {
        let result = CodexUsageAPIReader.parseUsage(Data(Self.sampleJSON.utf8), fetchedAt: Date())
        guard case .gauges(let gauges) = result else {
            XCTFail("expected .gauges, got \(result)")
            return
        }
        XCTAssertEqual(gauges.count, 1)
    }

    func test_parseUsage_both_null_is_corrupt() {
        let json = """
        {"rate_limit":{"primary_window":null,"secondary_window":null}}
        """
        let result = CodexUsageAPIReader.parseUsage(Data(json.utf8), fetchedAt: Date())
        XCTAssertEqual(result, .corrupt)
    }

    func test_parseUsage_garbage_is_corrupt() {
        let result = CodexUsageAPIReader.parseUsage(Data("not json".utf8), fetchedAt: Date())
        XCTAssertEqual(result, .corrupt)
    }

    // MARK: - makeRequest

    func test_makeRequest_url_method_headers() {
        let request = CodexUsageAPIReader.makeRequest(token: "fake-token-xyz", accountId: "fake-account")

        XCTAssertEqual(request.url, CodexUsageAPIReader.endpoint)
        XCTAssertEqual(request.url, URL(string: "https://chatgpt.com/backend-api/wham/usage"))
        XCTAssertEqual(request.httpMethod, "GET")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Authorization"), "Bearer fake-token-xyz")
        XCTAssertEqual(request.value(forHTTPHeaderField: "ChatGPT-Account-Id"), "fake-account")
        XCTAssertEqual(request.value(forHTTPHeaderField: "Accept"), "application/json")
        XCTAssertEqual(request.timeoutInterval, 10)
        XCTAssertEqual(request.cachePolicy, .reloadIgnoringLocalAndRemoteCacheData)
    }

    // MARK: - read

    private func authJSON(accessToken: String = "fake-token", accountId: String = "fake-account") -> Data {
        Data("""
        {"tokens":{"access_token":"\(accessToken)","account_id":"\(accountId)"}}
        """.utf8)
    }

    func test_read_no_auth_file_is_missing() async {
        var fetchCalled = false
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .notFound },
            fetch: { _ in
                fetchCalled = true
                throw URLError(.badURL)
            }
        )

        XCTAssertEqual(result, .missing("Codex にログインしてください"))
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, nil)
        XCTAssertFalse(fetchCalled)
    }

    func test_read_200_returns_gauges() async {
        let data = authJSON()
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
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
        let data = authJSON()
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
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
        let data = authJSON()
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .data(data) },
            fetch: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 429, httpVersion: nil, headerFields: ["Retry-After": "90"])!
                return (Data(), response)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertEqual(retryAfter, 90)
        XCTAssertEqual(failure, .http(429))
    }

    func test_read_429_without_retry_after_has_no_retryAfter() async {
        // The reader no longer defaults Retry-After to 300: the caller
        // (UsageStore) owns the exponential-backoff base now.
        let data = authJSON()
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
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

    func test_read_malformed_credentials_is_corrupt() async {
        var fetchCalled = false
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .data(Data("not json".utf8)) },
            fetch: { _ in
                fetchCalled = true
                throw URLError(.badURL)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .decode)
        XCTAssertFalse(fetchCalled)
    }

    func test_read_response_host_mismatch_is_corrupt() async {
        let data = authJSON()
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .data(data) },
            fetch: { _ in
                let evilURL = URL(string: "https://evil.example.com/usage")!
                let response = HTTPURLResponse(url: evilURL, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(Self.sampleJSON.utf8), response)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .network)
    }

    func test_default_auth_url() {
        let expected = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent(".codex/auth.json")
        XCTAssertEqual(CodexUsageAPIReader.defaultAuthURL, expected)
    }

    // MARK: - auth.json edge cases

    func test_description_redacts_account_id() {
        let credentials = CodexCredentials(accessToken: "fake-access", accountId: "acct-secret-123")
        XCTAssertFalse(credentials.description.contains("acct-secret-123"))
        XCTAssertFalse(credentials.debugDescription.contains("acct-secret-123"))
        XCTAssertFalse(credentials.description.contains("fake-access"))
    }

    func test_read_unreadable_auth_file_is_corrupt_not_missing() async {
        var fetchCalled = false
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .unreadable },
            fetch: { _ in
                fetchCalled = true
                throw URLError(.badURL)
            }
        )

        XCTAssertEqual(result, .corrupt)
        XCTAssertNil(retryAfter)
        XCTAssertEqual(failure, .unreadable)
        XCTAssertFalse(fetchCalled)
    }

    func test_read_api_key_mode_is_missing_with_no_time_backoff() async {
        for json in [
            #"{"OPENAI_API_KEY":"sk-fake","tokens":null}"#,
            #"{"auth_mode":"apikey","OPENAI_API_KEY":"sk-fake"}"#
        ] {
            var fetchCalled = false
            let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
                now: Date(),
                credentialsData: { .data(Data(json.utf8)) },
                fetch: { _ in
                    fetchCalled = true
                    throw URLError(.badURL)
                }
            )

            XCTAssertEqual(result, .missing("Codex は API キー利用のため使用量を取得できません"), json)
            XCTAssertNil(retryAfter, json)
            XCTAssertNil(failure, json)
            XCTAssertFalse(fetchCalled, json)
        }
    }

    // MARK: - parseAuth

    func test_parseAuth_credentials() {
        XCTAssertEqual(CodexUsageAPIReader.parseAuth(authJSON()), .credentials(CodexCredentials(accessToken: "fake-token", accountId: "fake-account")))
    }

    func test_parseAuth_api_key_mode_requires_tokens_absent() {
        for json in [
            #"{"OPENAI_API_KEY":"sk-fake","tokens":null}"#,
            #"{"auth_mode":"apikey","OPENAI_API_KEY":"sk-fake"}"#
        ] {
            XCTAssertEqual(CodexUsageAPIReader.parseAuth(Data(json.utf8)), .apiKeyMode, json)
        }
    }

    func test_parseAuth_empty_object_is_not_logged_in() {
        XCTAssertEqual(CodexUsageAPIReader.parseAuth(Data("{}".utf8)), .notLoggedIn)
    }

    func test_parseAuth_tokens_missing_account_id_without_api_key_is_not_logged_in() {
        let json = #"{"tokens":{"access_token":"fake-access"}}"#
        XCTAssertEqual(CodexUsageAPIReader.parseAuth(Data(json.utf8)), .notLoggedIn)
    }

    func test_parseAuth_garbage_is_malformed() {
        XCTAssertEqual(CodexUsageAPIReader.parseAuth(Data("not json".utf8)), .malformed)
    }

    func test_read_empty_object_auth_is_missing_not_logged_in() async {
        var fetchCalled = false
        let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .data(Data("{}".utf8)) },
            fetch: { _ in
                fetchCalled = true
                throw URLError(.badURL)
            }
        )

        XCTAssertEqual(result, .missing("Codex にログインしてください"))
        XCTAssertNil(retryAfter)
        XCTAssertNil(failure)
        XCTAssertFalse(fetchCalled)
    }

    // MARK: - API-key mode mtime caching

    func test_read_api_key_mode_same_mtime_skips_rereading_auth_file() async {
        let reads = Counter()
        let cache = CredentialCache<CodexCredentials>()
        let mtime = Date(timeIntervalSince1970: 1_800_000_000)
        let json = #"{"OPENAI_API_KEY":"sk-fake","tokens":null}"#

        for _ in 0..<3 {
            var fetchCalled = false
            let (result, retryAfter, failure) = await CodexUsageAPIReader.read(
                now: Date(),
                credentialsData: { reads.increment(); return .data(Data(json.utf8)) },
                modificationDate: { mtime },
                cache: cache,
                fetch: { _ in
                    fetchCalled = true
                    throw URLError(.badURL)
                }
            )
            XCTAssertEqual(result, .missing("Codex は API キー利用のため使用量を取得できません"))
            XCTAssertNil(retryAfter)
            XCTAssertNil(failure)
            XCTAssertFalse(fetchCalled)
        }

        XCTAssertEqual(reads.value, 1)
    }

    func test_read_api_key_mode_mtime_change_to_oauth_fetches_and_connects() async {
        let cache = CredentialCache<CodexCredentials>()
        var mtime = Date(timeIntervalSince1970: 1_800_000_000)
        let apiKeyJSON = #"{"OPENAI_API_KEY":"sk-fake","tokens":null}"#

        let (first, _, _) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .data(Data(apiKeyJSON.utf8)) },
            modificationDate: { mtime },
            cache: cache,
            fetch: { _ in throw URLError(.badURL) }
        )
        XCTAssertEqual(first, .missing("Codex は API キー利用のため使用量を取得できません"))

        mtime = mtime.addingTimeInterval(5)
        let oauthData = authJSON()
        let (second, _, _) = await CodexUsageAPIReader.read(
            now: Date(),
            credentialsData: { .data(oauthData) },
            modificationDate: { mtime },
            cache: cache,
            fetch: { request in
                let response = HTTPURLResponse(url: request.url!, statusCode: 200, httpVersion: nil, headerFields: nil)!
                return (Data(Self.sampleJSON.utf8), response)
            }
        )
        guard case .gauges = second else { return XCTFail("expected .gauges, got \(second)") }
    }

    func test_loadCredentials_distinguishes_missing_from_unreadable() throws {
        // Running as root (e.g. some CI sandboxes) ignores file-mode
        // permissions entirely, so the "unreadable" case below can't occur.
        try XCTSkipIf(getuid() == 0, "root ignores POSIX permissions")

        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        XCTAssertEqual(CodexUsageAPIReader.loadCredentials(url: dir.appendingPathComponent("absent.json")), .notFound)

        let locked = dir.appendingPathComponent("auth.json")
        try Data("{}".utf8).write(to: locked)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path) }
        XCTAssertEqual(CodexUsageAPIReader.loadCredentials(url: locked), .unreadable)

        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: locked.path)
        XCTAssertEqual(CodexUsageAPIReader.loadCredentials(url: locked), .data(Data("{}".utf8)))
    }
}
