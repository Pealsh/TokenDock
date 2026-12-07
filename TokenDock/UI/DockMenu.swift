import AppKit

/// Builds the right-click menu shown over the dock bar (2026-12-07 設定
/// ウィンドウ整理: now just the two providers' connection lines, "設定…"
/// (⌘,) and "今すぐ更新", and "終了" — everything else (配置・外観・サイズ・
/// ゲージ・ログイン時に起動 など) moved to the SwiftUI `Settings` window).
@MainActor
enum DockMenu {
    static func build(
        claudeConnection: ConnectionState,
        codexConnection: ConnectionState,
        claudeApiSkipUntil: Date? = nil,
        codexApiSkipUntil: Date? = nil,
        now: Date = Date(),
        language: AppLanguage = .japanese,
        loginFailed: Bool = false,
        login: @escaping (Provider) -> Void,
        retryClaude: @escaping () -> Void = {},
        openSettings: @escaping () -> Void,
        refreshNow: @escaping () -> Void,
        quit: @escaping () -> Void
    ) -> NSMenu {
        let menu = NSMenu()

        if loginFailed {
            menu.addItem(infoItem(title: language.text("ログインの起動に失敗しました")))
        }
        for item in connectionItems(
            claudeConnection: claudeConnection,
            codexConnection: codexConnection,
            claudeApiSkipUntil: claudeApiSkipUntil,
            codexApiSkipUntil: codexApiSkipUntil,
            now: now,
            language: language,
            login: login,
            retryClaude: retryClaude
        ) {
            menu.addItem(item)
        }
        menu.addItem(.separator())

        menu.addItem(settingsItem(language: language, action: openSettings))
        menu.addItem(plainItem(title: language.text("今すぐ更新"), action: refreshNow))

        menu.addItem(.separator())

        menu.addItem(plainItem(title: language.text("終了"), action: quit))

        return menu
    }

    /// Replaces the "接続" section of an already-built (possibly open)
    /// menu in place, so results that arrive after the menu opened (the
    /// open triggers a re-poll when the last one is stale) show up without
    /// reopening it. Everything else in the menu is left untouched.
    static func refreshConnectionSection(
        in menu: NSMenu,
        claudeConnection: ConnectionState,
        codexConnection: ConnectionState,
        claudeApiSkipUntil: Date? = nil,
        codexApiSkipUntil: Date? = nil,
        now: Date = Date(),
        language: AppLanguage = .japanese,
        login: @escaping (Provider) -> Void,
        retryClaude: @escaping () -> Void
    ) {
        guard let firstIndex = menu.items.firstIndex(where: { $0.tag == connectionTag }) else { return }
        for item in menu.items where item.tag == connectionTag {
            menu.removeItem(item)
        }
        let items = connectionItems(
            claudeConnection: claudeConnection,
            codexConnection: codexConnection,
            claudeApiSkipUntil: claudeApiSkipUntil,
            codexApiSkipUntil: codexApiSkipUntil,
            now: now,
            language: language,
            login: login,
            retryClaude: retryClaude
        )
        for (offset, item) in items.enumerated() {
            menu.insertItem(item, at: firstIndex + offset)
        }
    }

    /// Marks the "接続" section's items so `refreshConnectionSection` can
    /// find them.
    private static let connectionTag = 0x7D_C0

    /// Top "接続" section: a disabled info line per provider, then, after a
    /// Keychain denial or a Claude 401 (expired/revoked auth), "Claude の
    /// 取得を再試行", then a "〜にログイン…" action for each provider that
    /// isn't connected.
    private static func connectionItems(
        claudeConnection: ConnectionState,
        codexConnection: ConnectionState,
        claudeApiSkipUntil: Date? = nil,
        codexApiSkipUntil: Date? = nil,
        now: Date = Date(),
        language: AppLanguage = .japanese,
        login: @escaping (Provider) -> Void,
        retryClaude: @escaping () -> Void
    ) -> [NSMenuItem] {
        var items = [
            infoItem(title: claudeConnection.infoLine(provider: .claude, now: now, apiSkipUntil: claudeApiSkipUntil, language: language)),
            infoItem(title: codexConnection.infoLine(provider: .codex, now: now, apiSkipUntil: codexApiSkipUntil, language: language))
        ]
        if claudeConnection == .keychainDenied || claudeConnection == .error(.http(401)) {
            items.append(plainItem(title: language.text("Claude の取得を再試行"), action: retryClaude))
        }
        if claudeConnection != .connected {
            items.append(plainItem(title: language.text("Claude にログイン…")) { login(.claude) })
        }
        if codexConnection != .connected {
            items.append(plainItem(title: language.text("Codex にログイン…")) { login(.codex) })
        }
        for item in items { item.tag = connectionTag }
        return items
    }

    /// "設定…" (⌘,): `action` is `DockPanelController.openSettings()`,
    /// which activates the app (an `LSUIElement` app has no Dock icon or
    /// menu bar to click on, so without this the Settings window can open
    /// behind whatever's in front) and then calls the SwiftUI
    /// `OpenSettingsAction` it captured from the dock bar's own view's
    /// environment — there's no AppKit-level API to open a `Settings`
    /// scene directly, so the action has to come from a live SwiftUI view.
    private static func settingsItem(language: AppLanguage, action: @escaping () -> Void) -> NSMenuItem {
        let item = plainItem(title: language.text("設定…"), action: action)
        item.keyEquivalent = ","
        return item
    }

    private static func infoItem(title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private static func plainItem(title: String, action: @escaping () -> Void) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(MenuAction.invoke), keyEquivalent: "")
        let wrapper = MenuAction(action)
        item.target = wrapper
        item.representedObject = wrapper
        return item
    }
}

/// Target/action trampoline so menu items can carry a plain closure.
/// Retained via `NSMenuItem.representedObject` (strong) for the item's
/// lifetime, since `NSMenuItem.target` itself is weak.
@MainActor
private final class MenuAction: NSObject {
    private let handler: () -> Void

    init(_ handler: @escaping () -> Void) {
        self.handler = handler
    }

    @objc func invoke() {
        handler()
    }
}
