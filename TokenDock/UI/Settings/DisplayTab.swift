import SwiftUI

/// Settings window「表示」タブ (spec §1): ゲージごとの ON/OFF（実際の枠名）と
/// Claude Token / Codex Token の ON/OFF. Moved out of the right-click
/// menu's「ゲージ」submenu 2026-12-07.
struct DisplayTab: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: UsageStore

    var body: some View {
        Form {
            // A disconnected provider offers no gauge or Token toggle at
            // all: there's nothing to show/hide for a service TokenDock
            // isn't reading (same rule the old menu followed).
            ForEach(GaugeID.allCases.filter { !settings.disabledProviders.contains($0.provider) }, id: \.self) { id in
                Toggle(settings.language.text(GaugeNaming.menuTitle(for: id, slots: store.slots)), isOn: gaugeBinding(id))
            }

            if !settings.disabledProviders.contains(.claude) {
                Toggle("Claude Token", isOn: $settings.showClaudeMonth)
            }
            if !settings.disabledProviders.contains(.codex) {
                Toggle("Codex Token", isOn: $settings.showCodexMonth)
            }
        }
        .padding(20)
    }

    private func gaugeBinding(_ id: GaugeID) -> Binding<Bool> {
        Binding(
            get: { settings.enabledGauges.contains(id) },
            set: { isOn in
                if isOn {
                    settings.enabledGauges.insert(id)
                } else {
                    settings.enabledGauges.remove(id)
                }
            }
        )
    }
}
