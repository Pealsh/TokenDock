import SwiftUI

/// Settings window「アカウント」タブ (spec §2): one `AccountRow` per
/// provider.
struct AccountsTab: View {
    var body: some View {
        Form {
            AccountRow(provider: .claude)
            AccountRow(provider: .codex)
        }
        .padding(20)
    }
}
