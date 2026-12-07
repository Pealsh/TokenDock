import AppKit
import Combine

/// Runs the right-click menu for `DockPanelController`: builds it (with a
/// re-poll when the last one is stale), keeps the open menu's "接続"
/// section current as poll results arrive, and handles the login / retry
/// actions.
@MainActor
final class DockMenuController {
    private let store: UsageStore
    private let settings: AppSettings
    private var cancellables: Set<AnyCancellable> = []
    /// The menu last handed out. `NSMenu.popUpContextMenu` holds it only
    /// while it's open, so this goes `nil` once it closes.
    private weak var openMenu: NSMenu?
    private var loginLaunchFailed = false
    /// "設定…"'s action: a no-op until `DockPanelController` sets it (once
    /// it's safe to capture `self` — see its `init`) to the SwiftUI
    /// `OpenSettingsAction` it captured from the dock bar's own view.
    var openSettingsAction: () -> Void = {}

    init(store: UsageStore, settings: AppSettings) {
        self.settings = settings
        self.store = store
    }

    func start() {
        // `@Published` emits the new values before storing them.
        store.$claudeConnection.combineLatest(store.$codexConnection)
            .removeDuplicates { $0 == $1 }
            .dropFirst()
            .sink { [weak self] claude, codex in self?.refreshOpenMenu(claude: claude, codex: codex) }
            .store(in: &cancellables)
    }

    /// Builds the right-click menu, kicking off a re-poll if the last one
    /// is stale.
    func makeMenu() -> NSMenu {
        store.pollAPIsIfStale()
        let menu = DockMenu.build(
            claudeConnection: store.claudeConnection,
            codexConnection: store.codexConnection,
            claudeApiSkipUntil: store.claudeApiSkipUntil,
            codexApiSkipUntil: store.codexApiSkipUntil,
            language: settings.language,
            loginFailed: loginLaunchFailed,
            login: { [weak self] in self?.login($0) },
            retryClaude: { [weak self] in self?.retryClaude() },
            openSettings: { [weak self] in self?.openSettingsAction() },
            refreshNow: { [weak self] in self?.refreshNow() },
            quit: { NSApp.terminate(nil) }
        )
        loginLaunchFailed = false
        openMenu = menu
        return menu
    }

    /// Refresh fallback data now and poll each API if its interval has elapsed.
    private func refreshNow() {
        store.pollAPIsIfStale()
        Task { await store.reload() }
    }

    private func refreshOpenMenu(claude: ConnectionState, codex: ConnectionState) {
        guard let openMenu else { return }
        DockMenu.refreshConnectionSection(
            in: openMenu,
            claudeConnection: claude,
            codexConnection: codex,
            claudeApiSkipUntil: store.claudeApiSkipUntil,
            codexApiSkipUntil: store.codexApiSkipUntil,
            language: settings.language,
            login: { [weak self] in self?.login($0) },
            retryClaude: { [weak self] in self?.retryClaude() }
        )
    }

    /// A failed launch beeps now and says so at the top of the next menu.
    private func login(_ provider: Provider) {
        if !LoginLauncher.launch(.login(provider)) {
            NSSound.beep()
            loginLaunchFailed = true
        }
    }

    private func retryClaude() {
        Task { await store.retryClaudeNow() }
    }
}
