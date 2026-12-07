import XCTest
@testable import TokenDock

@MainActor
final class DockMenuTests: XCTestCase {
    func test_english_menu_localizes_actions_and_connection_status() {
        let now = Date(timeIntervalSince1970: 1_000)
        let menu = DockMenu.build(
            claudeConnection: .error(.http(429)),
            codexConnection: .connected,
            claudeApiSkipUntil: now.addingTimeInterval(61),
            now: now,
            language: .english,
            login: { _ in },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )
        XCTAssertEqual(menu.items[0].title, "Claude  △ Connection error (Rate limited · 2 min remaining)")
        XCTAssertEqual(menu.items[1].title, "Codex  ● Connected")
        XCTAssertTrue(menu.items.contains { $0.title == "Settings…" })
        XCTAssertTrue(menu.items.contains { $0.title == "Refresh Now" })
        XCTAssertTrue(menu.items.contains { $0.title == "Quit" })
    }

    func topTitles(_ menu: NSMenu, count: Int) -> [String] {
        menu.items.prefix(count).map(\.title)
    }

    func perform(_ item: NSMenuItem) {
        if let action = item.action {
            _ = item.target?.perform(action)
        }
    }

    // MARK: - Overall shape (2026-12-07 簡素化: 設定ウィンドウへ移した項目を除いた形)

    func test_connected_providers_menu_has_the_short_shape() {
        var refreshed = 0
        var settingsOpened = 0
        let menu = DockMenu.build(
            claudeConnection: .connected,
            codexConnection: .connected,
            login: { _ in XCTFail("should not be called") },
            openSettings: { settingsOpened += 1 },
            refreshNow: { refreshed += 1 },
            quit: {}
        )

        XCTAssertEqual(menu.items[0].title, "Claude  ● 接続済み")
        XCTAssertFalse(menu.items[0].isEnabled)
        XCTAssertEqual(menu.items[1].title, "Codex  ● 接続済み")
        XCTAssertTrue(menu.items[2].isSeparatorItem)
        XCTAssertEqual(menu.items[3].title, "設定…")
        XCTAssertEqual(menu.items[3].keyEquivalent, ",")
        XCTAssertEqual(menu.items[4].title, "今すぐ更新")
        XCTAssertTrue(menu.items[5].isSeparatorItem)
        XCTAssertEqual(menu.items[6].title, "終了")
        XCTAssertEqual(menu.items.count, 7)

        perform(menu.items[3])
        XCTAssertEqual(settingsOpened, 1)
        perform(menu.items[4])
        XCTAssertEqual(refreshed, 1)
    }

    func test_not_logged_in_providers_get_login_items_before_the_separator() {
        var loggedInProviders: [Provider] = []
        let menu = DockMenu.build(
            claudeConnection: .notLoggedIn,
            codexConnection: .notLoggedIn,
            login: { loggedInProviders.append($0) },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )

        let titles = topTitles(menu, count: 6)
        XCTAssertEqual(titles[0], "Claude  ○ 未ログイン")
        XCTAssertEqual(titles[1], "Codex  ○ 未ログイン")
        XCTAssertEqual(titles[2], "Claude にログイン…")
        XCTAssertEqual(titles[3], "Codex にログイン…")
        XCTAssertTrue(menu.items[4].isSeparatorItem)
        XCTAssertEqual(titles[5], "設定…")

        perform(menu.items[2])
        XCTAssertEqual(loggedInProviders, [.claude])
    }

    func test_keychainDenied_claude_gets_retry_item_and_login_item() {
        var retried = 0
        let menu = DockMenu.build(
            claudeConnection: .keychainDenied,
            codexConnection: .connected,
            login: { _ in },
            retryClaude: { retried += 1 },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )

        let titles = topTitles(menu, count: 5)
        XCTAssertEqual(titles[0], "Claude  △ キーチェーンの許可が必要")
        XCTAssertEqual(titles[1], "Codex  ● 接続済み")
        XCTAssertEqual(titles[2], "Claude の取得を再試行")
        XCTAssertEqual(titles[3], "Claude にログイン…")
        XCTAssertTrue(menu.items[4].isSeparatorItem)

        perform(menu.items[2])
        XCTAssertEqual(retried, 1)
    }

    func test_other_states_have_no_retry_item() {
        let menu = DockMenu.build(
            claudeConnection: .error(.network),
            codexConnection: .connected,
            login: { _ in },
            retryClaude: { XCTFail("should not be offered") },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )

        XCTAssertFalse(menu.items.contains { $0.title == "Claude の取得を再試行" })
    }

    func test_claude_http401_also_gets_retry_item() {
        var retried = 0
        let menu = DockMenu.build(
            claudeConnection: .error(.http(401)),
            codexConnection: .connected,
            login: { _ in },
            retryClaude: { retried += 1 },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )

        let titles = topTitles(menu, count: 4)
        XCTAssertEqual(titles[0], "Claude  △ 接続エラー（認証切れ・HTTP 401）")
        XCTAssertEqual(titles[2], "Claude の取得を再試行")

        perform(menu.items[2])
        XCTAssertEqual(retried, 1)
    }

    func test_claude_http429_shows_minutes_from_skipUntil() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let menu = DockMenu.build(
            claudeConnection: .error(.http(429)),
            codexConnection: .connected,
            claudeApiSkipUntil: now.addingTimeInterval(61),
            now: now,
            login: { _ in },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )

        XCTAssertEqual(menu.items[0].title, "Claude  △ 接続エラー（取得制限中・あと 2 分）")
        // 429 alone (no 401) gets no retry item.
        XCTAssertFalse(menu.items.contains { $0.title == "Claude の取得を再試行" })
    }

    func test_refreshConnectionSection_updates_open_menu_in_place() {
        let menu = DockMenu.build(
            claudeConnection: .checking,
            codexConnection: .notLoggedIn,
            login: { _ in },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )
        let restBefore = menu.items.drop { !$0.isSeparatorItem }.map(\.title)

        DockMenu.refreshConnectionSection(
            in: menu,
            claudeConnection: .connected,
            codexConnection: .connected,
            login: { _ in },
            retryClaude: {}
        )

        XCTAssertEqual(menu.items[0].title, "Claude  ● 接続済み")
        XCTAssertEqual(menu.items[1].title, "Codex  ● 接続済み")
        XCTAssertTrue(menu.items[2].isSeparatorItem)
        XCTAssertEqual(menu.items.drop { !$0.isSeparatorItem }.map(\.title), restBefore)
    }

    func test_login_failure_notice_is_shown_at_top() {
        let menu = DockMenu.build(
            claudeConnection: .connected,
            codexConnection: .connected,
            loginFailed: true,
            login: { _ in },
            openSettings: {},
            refreshNow: {},
            quit: {}
        )

        XCTAssertEqual(menu.items[0].title, "ログインの起動に失敗しました")
        XCTAssertFalse(menu.items[0].isEnabled)
        XCTAssertEqual(menu.items[1].title, "Claude  ● 接続済み")
    }

    func test_quit_item_invokes_quit() {
        var quit = 0
        let menu = DockMenu.build(
            claudeConnection: .connected,
            codexConnection: .connected,
            login: { _ in },
            openSettings: {},
            refreshNow: {},
            quit: { quit += 1 }
        )

        guard let item = menu.items.first(where: { $0.title == "終了" }) else {
            return XCTFail("expected a 終了 item")
        }
        perform(item)
        XCTAssertEqual(quit, 1)
    }
}
