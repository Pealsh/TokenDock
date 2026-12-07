import SwiftUI

/// The 3 pages of 初回の案内 (spec §3), in order. Pure navigation model —
/// no UI, no state — so it's tested directly (`OnboardingTests`).
enum OnboardingPage: Int, CaseIterable, Equatable {
    case intro
    case accounts
    case keychain

    var next: OnboardingPage? { OnboardingPage(rawValue: rawValue + 1) }
    var previous: OnboardingPage? { OnboardingPage(rawValue: rawValue - 1) }
    var isLast: Bool { self == .keychain }

    /// Maps the DEBUG `-OnboardingPage 1|2|3` launch argument's value
    /// (1-based, matching how a person would say "page 2") to a page.
    /// `nil` for anything out of range or not a number.
    init?(oneBasedArgument raw: String) {
        guard let oneBased = Int(raw) else { return nil }
        self.init(rawValue: oneBased - 1)
    }
}

/// 初回の案内 (spec §3): 3 pages shown once, the first time TokenDock
/// launches with no `didOnboard` setting. Hosted by
/// `OnboardingWindowController` in a plain titled window (not the bar's
/// Liquid Glass panel style). Only 「始める」 on the last page calls
/// `onFinish` — closing the window early (red button) leaves
/// `didOnboard` untouched, so it shows again next launch.
/// Reports the onboarding content's measured size up to `onSizeChange`
/// below — used instead of `NSHostingController`'s automatic
/// `preferredContentSize` window-tracking, which crashes here (an AppKit
/// "too many Update Constraints in Window passes" exception) for this
/// non-resizable titled window. Measuring explicitly and resizing the
/// window ourselves, once per page change, sidesteps that feedback loop
/// entirely.
private struct OnboardingSizeKey: PreferenceKey {
    static var defaultValue: CGSize = .zero
    static func reduce(value: inout CGSize, nextValue: () -> CGSize) {
        value = nextValue()
    }
}

struct OnboardingView: View {
    @EnvironmentObject private var settings: AppSettings
    @EnvironmentObject private var store: UsageStore
    @EnvironmentObject private var accounts: AccountsModel

    @State private var page: OnboardingPage
    /// Called once, when 「始める」 is pressed on the last page — the
    /// window controller uses this to close the window. `didOnboard` is
    /// set here, before calling it.
    let onFinish: () -> Void
    /// Called with the content's ideal size whenever it changes (page
    /// switch, or SwiftUI relaying out the same page) — `nil` outside
    /// `OnboardingWindowController` (e.g. in previews), where there's no
    /// window to resize.
    var onSizeChange: ((CGSize) -> Void)?

    init(startPage: OnboardingPage = .intro, onFinish: @escaping () -> Void, onSizeChange: ((CGSize) -> Void)? = nil) {
        _page = State(initialValue: startPage)
        self.onFinish = onFinish
        self.onSizeChange = onSizeChange
    }

    var body: some View {
        VStack(spacing: 20) {
            Group {
                switch page {
                case .intro: introPage
                case .accounts: accountsPage
                case .keychain: keychainPage
                }
            }
            .frame(maxWidth: .infinity, alignment: .top)

            pageControls
        }
        .padding(24)
        .frame(width: 440)
        // Each page's content height differs a lot (page 3 is much
        // shorter than page 2's two account rows); sizing to content
        // instead of a fixed height is what lets the measurement below
        // reflect each page's own natural height.
        .fixedSize(horizontal: false, vertical: true)
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: OnboardingSizeKey.self, value: proxy.size)
            }
        )
        .onPreferenceChange(OnboardingSizeKey.self) { size in
            guard size != .zero else { return }
            onSizeChange?(size)
        }
    }

    // MARK: - Page 1: TokenDock とは

    private var introPage: some View {
        VStack(spacing: 16) {
            Text(settings.language.text("TokenDock とは"))
                .font(.title2).bold()
            Text(settings.language.text("Claude と Codex のプラン上限の残りを画面の端に表示します"))
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            LanguagePicker()
            barPreview
                .padding(.top, 8)
        }
    }

    /// A small, inert mini-preview of the bar for page 1: `RingView`
    /// reused with sample data (not a real image asset), since the bar
    /// itself is just rings in production too.
    private var barPreview: some View {
        HStack(spacing: 16) {
            RingView(slot: OnboardingView.sampleSlot(.claude5h, usedPercent: 35), now: Date(), isHovered: false)
            RingView(slot: OnboardingView.sampleSlot(.codexPrimary, usedPercent: 60), now: Date(), isHovered: false)
        }
        .padding(16)
        .background(.quaternary, in: RoundedRectangle(cornerRadius: 16))
    }

    private static func sampleSlot(_ id: GaugeID, usedPercent: Double) -> GaugeSlot {
        GaugeSlot(
            id: id,
            gauge: Gauge(id: id, usedPercent: usedPercent, resetsAt: Date().addingTimeInterval(3600), updatedAt: Date()),
            message: nil
        )
    }

    // MARK: - Page 2: アカウント

    private var accountsPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(settings.language.text("アカウント"))
                .font(.title2).bold()
            Text(settings.language.text("見つかったサービスの状態です。ここからログインもできます。"))
                .fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 12) {
                AccountRow(provider: .claude)
                Divider()
                AccountRow(provider: .codex)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Page 3: キーチェーンの確認について

    private var keychainPage: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(settings.language.text("キーチェーンの確認について"))
                .font(.title2).bold()
            Text(settings.language.text("確認が出たら、ログインのパスワードを入れて『常に許可』を押してください。トークンは保存せず、Anthropic の使用量 API の認証にだけ使います。"))
                .fixedSize(horizontal: false, vertical: true)
            Button(settings.language.text("Claude に接続")) {
                Task { await store.retryClaudeNow() }
            }
            Text(settings.language.text(store.claudeConnection.title))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    // MARK: - Controls

    private var pageControls: some View {
        HStack {
            dots
            Spacer()
            if let previous = page.previous {
                Button(settings.language.text("戻る")) { page = previous }
            }
            if page.isLast {
                Button(settings.language.text("始める")) {
                    settings.didOnboard = true
                    store.resumeClaudeIfDeferred()
                    onFinish()
                }
                .keyboardShortcut(.defaultAction)
            } else if let next = page.next {
                Button(settings.language.text("次へ")) { page = next }
                .keyboardShortcut(.defaultAction)
            }
        }
    }

    private var dots: some View {
        HStack(spacing: 6) {
            ForEach(OnboardingPage.allCases, id: \.self) { candidate in
                Circle()
                    .fill(candidate == page ? Color.accentColor : Color.secondary.opacity(0.3))
                    .frame(width: 6, height: 6)
            }
        }
    }
}
