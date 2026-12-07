import SwiftUI

@main
struct TokenDockApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        Settings {
            SettingsView()
                .environmentObject(appDelegate)
        }
    }
}

/// Builds and starts the app's real state (`AppSettings`/`UsageStore`/
/// `AccountsModel`) and UI (`DockPanelController`) on launch — except
/// under test, where the test host just needs to launch without a dock
/// bar appearing on screen.
///
/// `ObservableObject` itself (rather than a separate wrapper type) so the
/// SwiftUI `Settings` scene — whose `body` SwiftUI may evaluate before
/// `applicationDidFinishLaunching` has run — can take it as an
/// `environmentObject` from the very start and simply wait (`settings`/
/// `store`/`accounts` are `nil` until launch finishes) instead of needing
/// a non-optional value that doesn't exist yet.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, ObservableObject {
    @Published private(set) var settings: AppSettings?
    @Published private(set) var store: UsageStore?
    @Published private(set) var accounts: AccountsModel?
    private var controller: DockPanelController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] == nil else {
            return
        }

        let settings = AppSettings()
        let store = UsageStore()
        let accounts = AccountsModel(
            store: store,
            settings: settings,
            credentialFingerprint: AccountsModel.defaultCredentialFingerprint
        )
        let controller = DockPanelController(store: store, settings: settings)

        self.settings = settings
        self.store = store
        self.accounts = accounts
        self.controller = controller

        controller.start()
        store.start(deferClaude: !settings.didOnboard)

        #if DEBUG
        DebugLaunchArguments.openSettingsIfRequested(controller)
        if DebugLaunchArguments.showOnboardingIfRequested(settings: settings, store: store, accounts: accounts) {
            return
        }
        #endif

        if !settings.didOnboard {
            OnboardingWindowController.shared.show(settings: settings, store: store, accounts: accounts)
        }
    }

    /// Reopening from Finder or Spotlight brings Settings forward.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        controller?.openSettings()
        return false
    }
}

#if DEBUG
/// Debug-only launch-argument handling so `scripts/` and manual QA can
/// drive the Settings window open (and pick a starting tab) for
/// screenshotting, without any such hook existing in a Release build.
/// `-OpenSettingsOnLaunch YES` / `-SettingsTab general|display|accounts`
/// land in `UserDefaults.standard` via Cocoa's own argument domain — read
/// back here, and by `SettingsView` for the starting tab.
enum DebugLaunchArguments {
    @MainActor
    static func openSettingsIfRequested(_ controller: DockPanelController) {
        guard UserDefaults.standard.bool(forKey: "OpenSettingsOnLaunch") else { return }
        // Tries right away (works once the Settings window already
        // exists from an earlier run via `openSettings`'s fallback), and
        // again the moment the bar actually appears (e.g. launched with
        // auto-hide on, where `DockBarView`'s `onAppear` — and the real
        // `OpenSettingsAction` it hands `controller` — can lag a run-loop
        // turn or more behind launch).
        controller.openSettings()
        controller.onBarDidAppear = { [weak controller] in controller?.openSettings() }
    }

    /// `-ShowOnboarding YES` forces the 初回の案内 window open regardless
    /// of `didOnboard`, for scripted screenshots. `-OnboardingPage 1|2|3`
    /// (1-based) picks which page it starts on; an invalid or missing
    /// value falls back to page 1. Returns whether it showed anything, so
    /// the caller skips its own normal `didOnboard` check.
    @MainActor
    static func showOnboardingIfRequested(settings: AppSettings, store: UsageStore, accounts: AccountsModel) -> Bool {
        guard UserDefaults.standard.bool(forKey: "ShowOnboarding") else { return false }
        let startPage = UserDefaults.standard.string(forKey: "OnboardingPage")
            .flatMap(OnboardingPage.init(oneBasedArgument:)) ?? .intro
        OnboardingWindowController.shared.show(settings: settings, store: store, accounts: accounts, startPage: startPage)
        return true
    }
}
#endif
