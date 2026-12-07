import SwiftUI

/// Settings window「一般」タブ (spec §1): 配置・外観・サイズ・常に表示/
/// 自動で隠す・ログイン時に起動・案内をもう一度見る・バージョン表示.
/// These all used to live in the right-click menu's 配置/外観/サイズ/
/// ログイン時に起動 submenus/items, moved here 2026-12-07.
struct GeneralTab: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: UsageStore
    @EnvironmentObject private var accounts: AccountsModel

    var body: some View {
        Form {
            LanguagePicker()
            Picker(settings.language.text("配置"), selection: $settings.edge) {
                ForEach(DockEdge.allCases, id: \.self) { edge in
                    Text(settings.language.text(edge.title)).tag(edge)
                }
            }

            Picker(settings.language.text("外観"), selection: $settings.appearance) {
                ForEach(DockAppearance.allCases, id: \.self) { appearance in
                    Text(settings.language.text(appearance.title)).tag(appearance)
                }
            }

            LabeledContent(settings.language.text("サイズ")) {
                VStack(alignment: .leading, spacing: 4) {
                    Slider(
                        value: Binding(
                            get: { Double(settings.scale) },
                            set: { settings.scale = CGFloat($0) }
                        ),
                        in: Double(AppSettings.minScale)...Double(AppSettings.maxScale),
                        step: 0.05
                    )
                    Text("\(Int((settings.scale * 100).rounded()))%")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Picker(settings.language.text("バーの表示"), selection: $settings.autoHide) {
                Text(settings.language.text("常に表示")).tag(false)
                Text(settings.language.text("自動で隠す")).tag(true)
            }
            .pickerStyle(.segmented)

            Toggle(settings.language.text("ログイン時に起動"), isOn: $settings.launchAtLogin)

            Button(settings.language.text("案内をもう一度見る")) {
                OnboardingWindowController.shared.show(settings: settings, store: store, accounts: accounts)
            }

            LabeledContent(settings.language.text("バージョン"), value: GeneralTab.version)
        }
        .padding(20)
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
}

struct LanguagePicker: View {
    @EnvironmentObject private var settings: AppSettings

    var body: some View {
        Picker(settings.language.text("言語 / Language"), selection: $settings.language) {
            ForEach(AppLanguage.allCases, id: \.self) { language in
                Text(language.name).tag(language)
            }
        }
    }
}
