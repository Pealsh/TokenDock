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
            Picker("配置", selection: $settings.edge) {
                ForEach(DockEdge.allCases, id: \.self) { edge in
                    Text(edge.title).tag(edge)
                }
            }

            Picker("外観", selection: $settings.appearance) {
                ForEach(DockAppearance.allCases, id: \.self) { appearance in
                    Text(appearance.title).tag(appearance)
                }
            }

            LabeledContent("サイズ") {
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

            Picker("バーの表示", selection: $settings.autoHide) {
                Text("常に表示").tag(false)
                Text("自動で隠す").tag(true)
            }
            .pickerStyle(.segmented)

            Toggle("ログイン時に起動", isOn: $settings.launchAtLogin)

            Button("案内をもう一度見る") {
                OnboardingWindowController.shared.show(settings: settings, store: store, accounts: accounts)
            }

            LabeledContent("バージョン", value: GeneralTab.version)
        }
        .padding(20)
    }

    private static var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }
}
