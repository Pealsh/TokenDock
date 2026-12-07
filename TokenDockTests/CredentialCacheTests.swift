import XCTest
@testable import TokenDock

/// Credentials are kept in memory and reused, so the Keychain (which may
/// show a permission prompt) and auth.json are read as rarely as possible.
final class CredentialCacheTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func claudeCredentialsData(expiresAt: Date) -> Data {
        Data("""
        {"claudeAiOauth":{"accessToken":"fake-token","refreshToken":"r","expiresAt":\(expiresAt.timeIntervalSince1970 * 1000)}}
        """.utf8)
    }

    func respond(_ status: Int, body: String = ClaudeUsageAPIReaderTests.sampleJSON) -> (URLRequest) async throws -> (Data, HTTPURLResponse) {
        { request in
            (Data(body.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    // MARK: - Claude (Keychain)

    func test_claude_five_successful_polls_read_keychain_once() async {
        let reads = Counter()
        let cache = CredentialCache<ClaudeCredentials>()
        let data = claudeCredentialsData(expiresAt: now.addingTimeInterval(3600))

        for i in 0..<5 {
            let (result, _, _) = await ClaudeUsageAPIReader.read(
                now: now.addingTimeInterval(TimeInterval(i * 60)),
                credentialsData: { reads.increment(); return .data(data) },
                cache: cache,
                fetch: respond(200)
            )
            guard case .gauges = result else { return XCTFail("poll \(i): \(result)") }
        }

        XCTAssertEqual(reads.value, 1)
    }

    func test_claude_401_causes_exactly_one_reread_on_next_poll() async {
        let reads = Counter()
        let cache = CredentialCache<ClaudeCredentials>()
        let data = claudeCredentialsData(expiresAt: now.addingTimeInterval(3600))
        let read: () -> ClaudeUsageAPIReader.KeychainRead = { reads.increment(); return .data(data) }

        _ = await ClaudeUsageAPIReader.read(now: now, credentialsData: read, cache: cache, fetch: respond(200))
        let (unauthorized, _, failure) = await ClaudeUsageAPIReader.read(now: now, credentialsData: read, cache: cache, fetch: respond(401))
        XCTAssertEqual(unauthorized, .corrupt)
        XCTAssertEqual(failure, .http(401))
        XCTAssertEqual(reads.value, 1)

        _ = await ClaudeUsageAPIReader.read(now: now, credentialsData: read, cache: cache, fetch: respond(200))
        _ = await ClaudeUsageAPIReader.read(now: now, credentialsData: read, cache: cache, fetch: respond(200))

        XCTAssertEqual(reads.value, 2)
    }

    func test_claude_rereads_when_cached_token_is_within_60s_of_expiry() async {
        let reads = Counter()
        let cache = CredentialCache<ClaudeCredentials>()
        let expiresAt = now.addingTimeInterval(600)
        let data = claudeCredentialsData(expiresAt: expiresAt)
        let read: () -> ClaudeUsageAPIReader.KeychainRead = { reads.increment(); return .data(data) }

        _ = await ClaudeUsageAPIReader.read(now: now, credentialsData: read, cache: cache, fetch: respond(200))
        _ = await ClaudeUsageAPIReader.read(now: expiresAt.addingTimeInterval(-120), credentialsData: read, cache: cache, fetch: respond(200))
        XCTAssertEqual(reads.value, 1)

        _ = await ClaudeUsageAPIReader.read(now: expiresAt.addingTimeInterval(-30), credentialsData: read, cache: cache, fetch: respond(200))

        XCTAssertEqual(reads.value, 2)
    }

    // MARK: - Codex (auth.json)

    static let codexAuth = Data(#"{"tokens":{"access_token":"fake-access","account_id":"fake-account"}}"#.utf8)

    func codexRespond(_ status: Int) -> (URLRequest) async throws -> (Data, HTTPURLResponse) {
        { request in
            (Data(CodexUsageAPIReaderTests.sampleJSON.utf8), HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!)
        }
    }

    func test_codex_reads_auth_file_once_while_its_mtime_is_unchanged() async {
        let reads = Counter()
        let cache = CredentialCache<CodexCredentials>()
        let mtime = now

        for _ in 0..<5 {
            let (result, _, _) = await CodexUsageAPIReader.read(
                now: now,
                credentialsData: { reads.increment(); return .data(Self.codexAuth) },
                modificationDate: { mtime },
                cache: cache,
                fetch: codexRespond(200)
            )
            guard case .gauges = result else { return XCTFail("\(result)") }
        }

        XCTAssertEqual(reads.value, 1)
    }

    func test_codex_rereads_when_mtime_changes_or_after_401() async {
        let reads = Counter()
        let cache = CredentialCache<CodexCredentials>()
        var mtime = now
        let read: () -> CodexUsageAPIReader.AuthFileRead = { reads.increment(); return .data(Self.codexAuth) }

        _ = await CodexUsageAPIReader.read(now: now, credentialsData: read, modificationDate: { mtime }, cache: cache, fetch: codexRespond(200))
        mtime = now.addingTimeInterval(5)
        _ = await CodexUsageAPIReader.read(now: now, credentialsData: read, modificationDate: { mtime }, cache: cache, fetch: codexRespond(200))
        XCTAssertEqual(reads.value, 2)

        _ = await CodexUsageAPIReader.read(now: now, credentialsData: read, modificationDate: { mtime }, cache: cache, fetch: codexRespond(401))
        XCTAssertEqual(reads.value, 2)
        _ = await CodexUsageAPIReader.read(now: now, credentialsData: read, modificationDate: { mtime }, cache: cache, fetch: codexRespond(200))
        _ = await CodexUsageAPIReader.read(now: now, credentialsData: read, modificationDate: { mtime }, cache: cache, fetch: codexRespond(200))

        XCTAssertEqual(reads.value, 3)
    }
}
