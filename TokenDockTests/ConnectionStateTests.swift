import XCTest
@testable import TokenDock

final class ConnectionStateTests: XCTestCase {
    func test_gauges_is_connected() {
        XCTAssertEqual(ConnectionState.from(result: .gauges([]), failure: nil), .connected)
    }

    func test_missing_is_notLoggedIn() {
        XCTAssertEqual(ConnectionState.from(result: .missing("x"), failure: nil), .notLoggedIn)
    }

    func test_corrupt_with_explicit_keychain_failure_is_keychainDenied() {
        XCTAssertEqual(ConnectionState.from(result: .corrupt, failure: .keychainDenied), .keychainDenied)
    }

    func test_corrupt_with_other_failures_is_error_carrying_the_failure() {
        for failure: APIFailure in [.http(401), .http(429), .http(500), .network, .decode, .expired, .unreadable] {
            XCTAssertEqual(ConnectionState.from(result: .corrupt, failure: failure), .error(failure), "\(failure)")
        }
    }

    func test_corrupt_with_no_failure_falls_back_to_network_error() {
        XCTAssertEqual(ConnectionState.from(result: .corrupt, failure: nil), .error(.network))
    }

    func test_infoLine_formats() {
        XCTAssertEqual(ConnectionState.connected.infoLine(provider: .claude), "Claude  ● 接続済み")
        XCTAssertEqual(ConnectionState.notLoggedIn.infoLine(provider: .codex), "Codex  ○ 未ログイン")
        XCTAssertEqual(ConnectionState.keychainDenied.infoLine(provider: .claude), "Claude  △ キーチェーンの許可が必要")
        XCTAssertEqual(ConnectionState.checking.infoLine(provider: .claude), "Claude  … 確認中")
    }

    // MARK: - infoLine reason text per APIFailure

    func test_infoLine_http401_shows_auth_expired() {
        XCTAssertEqual(
            ConnectionState.error(.http(401)).infoLine(provider: .claude),
            "Claude  △ 接続エラー（認証切れ・HTTP 401）"
        )
    }

    func test_infoLine_http429_with_known_backoff_shows_minutes_rounded_up() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let retryUntil = now.addingTimeInterval(125) // 2m05s -> rounds up to 3
        XCTAssertEqual(
            ConnectionState.error(.http(429)).infoLine(provider: .claude, now: now, apiSkipUntil: retryUntil),
            "Claude  △ 接続エラー（取得制限中・あと 3 分）"
        )
    }

    func test_infoLine_http429_without_known_backoff_omits_minutes() {
        XCTAssertEqual(
            ConnectionState.error(.http(429)).infoLine(provider: .claude),
            "Claude  △ 接続エラー（取得制限中）"
        )
    }

    func test_infoLine_http429_with_past_backoff_omits_minutes() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let pastRetryUntil = now.addingTimeInterval(-10)
        XCTAssertEqual(
            ConnectionState.error(.http(429)).infoLine(provider: .claude, now: now, apiSkipUntil: pastRetryUntil),
            "Claude  △ 接続エラー（取得制限中）"
        )
    }

    func test_infoLine_other_http_code_shows_code() {
        XCTAssertEqual(
            ConnectionState.error(.http(500)).infoLine(provider: .codex),
            "Codex  △ 接続エラー（HTTP 500）"
        )
    }

    func test_infoLine_network_failure() {
        XCTAssertEqual(
            ConnectionState.error(.network).infoLine(provider: .claude),
            "Claude  △ 接続エラー（通信できません）"
        )
    }

    func test_infoLine_decode_failure() {
        XCTAssertEqual(
            ConnectionState.error(.decode).infoLine(provider: .claude),
            "Claude  △ 接続エラー（応答を読めません）"
        )
    }

    func test_infoLine_expired_failure() {
        XCTAssertEqual(
            ConnectionState.error(.expired).infoLine(provider: .claude),
            "Claude  △ 接続エラー（ログインの期限切れ）"
        )
    }

    // MARK: - title / secondaryDetail (Accounts タブの行表示用)

    func test_title_is_the_short_state_word() {
        XCTAssertEqual(ConnectionState.connected.title, "接続済み")
        XCTAssertEqual(ConnectionState.notLoggedIn.title, "未ログイン")
        XCTAssertEqual(ConnectionState.checking.title, "確認中")
        XCTAssertEqual(ConnectionState.keychainDenied.title, "キーチェーンの許可が必要")
        XCTAssertEqual(ConnectionState.error(.http(401)).title, "接続エラー")
    }

    func test_secondaryDetail_is_nil_outside_error() {
        XCTAssertNil(ConnectionState.connected.secondaryDetail())
        XCTAssertNil(ConnectionState.notLoggedIn.secondaryDetail())
        XCTAssertNil(ConnectionState.checking.secondaryDetail())
        XCTAssertNil(ConnectionState.keychainDenied.secondaryDetail())
    }

    func test_secondaryDetail_carries_the_error_reason() {
        XCTAssertEqual(ConnectionState.error(.http(401)).secondaryDetail(), "認証切れ・HTTP 401")

        let now = Date(timeIntervalSince1970: 1_800_000_000)
        XCTAssertEqual(
            ConnectionState.error(.http(429)).secondaryDetail(now: now, apiSkipUntil: now.addingTimeInterval(61)),
            "取得制限中・あと 2 分"
        )
    }
}
