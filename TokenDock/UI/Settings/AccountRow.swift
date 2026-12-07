import SwiftUI

/// One provider's row in the Accounts tab (spec §2): colored-dot status
/// (with the error reason, if any, in a small line underneath), the
/// login/disconnect/reconnect/retry button for whatever `AccountsModel`
/// says this provider's state is right now, and a "…" overflow menu for
/// "CLI からもログアウト…" (with its confirmation dialog, spec §2's text).
struct AccountRow: View {
    let provider: Provider

    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: UsageStore
    @EnvironmentObject private var accounts: AccountsModel
    @State private var showingLogoutConfirm = false

    private var isDisabled: Bool { accounts.isDisabled(provider) }
    private var phase: AccountPhase { accounts.phase[provider] ?? .idle }
    private var connection: ConnectionState { accounts.status(for: provider) }

    var body: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(provider.displayName).bold()
                    statusLabel
                }
                if let detail = secondaryDetail {
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer()

            actionButton

            Menu {
                Button("CLI からもログアウト…") { showingLogoutConfirm = true }
            } label: {
                Text("…")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
        }
        .alert("CLI からもログアウトしますか？", isPresented: $showingLogoutConfirm) {
            Button("ログアウト", role: .destructive) { accounts.logoutCLI(provider) }
            Button("キャンセル", role: .cancel) {}
        } message: {
            Text(provider.logoutConfirmMessage)
        }
    }

    @ViewBuilder
    private var statusLabel: some View {
        HStack(spacing: 4) {
            Circle().fill(dotColor).frame(width: 8, height: 8)
            switch phase {
            case .waitingForLogin:
                ProgressView().controlSize(.mini)
                Text("ログイン待ち…")
            case .justConnected:
                Text("✓ 接続しました")
            case .loginTimedOut:
                Text("ログインが確認できませんでした")
            case .idle:
                Text(isDisabled ? "切断中" : connection.title)
            }
        }
        .foregroundStyle(.secondary)
    }

    private var secondaryDetail: String? {
        guard case .idle = phase, !isDisabled else { return nil }
        return connection.secondaryDetail()
    }

    private var dotColor: Color {
        switch phase {
        case .waitingForLogin: return .yellow
        case .justConnected: return .green
        case .loginTimedOut: return .orange
        case .idle:
            if isDisabled { return .gray }
            switch connection {
            case .connected: return .green
            case .notLoggedIn, .checking: return .gray
            case .keychainDenied, .error: return .orange
            }
        }
    }

    @ViewBuilder
    private var actionButton: some View {
        switch phase {
        case .waitingForLogin:
            EmptyView()
        case .justConnected:
            Button("切断") { accounts.disconnect(provider) }
        case .loginTimedOut:
            Button("もう一度") { accounts.login(provider) }
        case .idle:
            if isDisabled {
                Button("再接続") { accounts.reconnect(provider) }
            } else if connection == .connected {
                Button("切断") { accounts.disconnect(provider) }
            } else {
                Button("ログイン") { accounts.login(provider) }
            }
        }
    }
}
