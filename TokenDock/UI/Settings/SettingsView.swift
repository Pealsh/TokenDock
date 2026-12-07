import SwiftUI

/// Which tab is selected. `rawValue` doubles as the DEBUG `-SettingsTab`
/// launch argument's expected spelling.
enum SettingsTab: String, Hashable {
    case general
    case display
    case accounts
}

/// The `Settings` scene's root view (spec §1): 3 tabs — 一般 / 表示 /
/// アカウント. Reads `settings`/`store`/`accounts` from `AppDelegate`
/// (handed down as an `environmentObject`, see `TokenDockApp`); until
/// `applicationDidFinishLaunching` has populated them this just shows a
/// spinner, which in practice never shows for more than an instant since
/// the window can't open before then anyway.
struct SettingsView: View {
    @EnvironmentObject private var appDelegate: AppDelegate
    @State private var selection: SettingsTab = SettingsView.initialTab()

    var body: some View {
        if let settings = appDelegate.settings, let store = appDelegate.store, let accounts = appDelegate.accounts {
            SettingsTabs(settings: settings, store: store, accounts: accounts, selection: $selection)
        } else {
            ProgressView()
                .frame(width: 420, height: 200)
        }
    }

    /// DEBUG-only: `-SettingsTab general|display|accounts`, for scripted
    /// screenshots of each tab. Always `.general` in a Release build.
    private static func initialTab() -> SettingsTab {
        #if DEBUG
        if let raw = UserDefaults.standard.string(forKey: "SettingsTab"), let tab = SettingsTab(rawValue: raw) {
            return tab
        }
        #endif
        return .general
    }
}


private struct SettingsTabs: View {
    @ObservedObject var settings: AppSettings
    let store: UsageStore
    let accounts: AccountsModel
    @Binding var selection: SettingsTab

    var body: some View {
        TabView(selection: $selection) {
            GeneralTab()
                .tabItem { Label(settings.language.text("一般"), systemImage: "gearshape") }
                .tag(SettingsTab.general)
            DisplayTab()
                .tabItem { Label(settings.language.text("表示"), systemImage: "eye") }
                .tag(SettingsTab.display)
            AccountsTab()
                .tabItem { Label(settings.language.text("アカウント"), systemImage: "person.crop.circle") }
                .tag(SettingsTab.accounts)
        }
        .environmentObject(settings)
        .environmentObject(store)
        .environmentObject(accounts)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }
}
