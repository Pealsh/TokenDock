import Foundation
import Security

/// Where a provider's login attempt stands, driven by `AccountsModel.tick()`.
/// `idle` also covers "never logged in via TokenDock this run" — the row
/// falls back to `status(for:)` for its actual connection state.
enum AccountPhase: Equatable {
    case idle
    case waitingForLogin(since: Date)
    case justConnected
    case loginTimedOut
}

/// Something `AccountsModel` can stop later — `Timer` conforms via the
/// extension below. Lets tests inject a fake in place of a real `Timer`
/// (see `scheduleTicker`).
protocol TickerToken {
    func cancel()
}

extension Timer: TickerToken {
    func cancel() { invalidate() }
}

/// Drives the account rows' login/disconnect/logout actions (spec §2):
/// opens the CLI login in Terminal and tracks "ログイン待ち…" locally
/// (never hitting the network beyond the confirmation polls it fires),
/// turns "切断" into `AppSettings.disabledProviders`, and can also sign
/// the CLI itself out. Doesn't own `UsageStore`'s connection state — only
/// reads it (`status(for:)`) and triggers its existing poll functions.
@MainActor
final class AccountsModel: ObservableObject {
    @Published private(set) var phase: [Provider: AccountPhase] = [:]

    /// How long a `waitingForLogin` episode is allowed to run before
    /// giving up ("ログインが確認できませんでした").
    static let loginTimeout: TimeInterval = 300
    /// How long "✓ 接続しました" (`justConnected`) stays up before the row
    /// settles back to its normal connected display.
    static let justConnectedDuration: TimeInterval = 3

    private let store: UsageStore
    private let settings: AppSettings
    private let launch: (LauncherCommand) -> Bool
    /// A cheap, local, no-network signature of a provider's saved
    /// credentials (`nil` = none saved). `tick()` never calls this to
    /// decide anything beyond "did this change" — see `fingerprintsSeen`.
    private let credentialFingerprint: (Provider) -> String?
    private let clock: () -> Date
    private let tickInterval: TimeInterval
    private let scheduleTicker: (TimeInterval, @escaping () -> Void) -> TickerToken

    /// Every fingerprint value already reacted to (polled for) during the
    /// current `waitingForLogin` episode, seeded at `login()` with
    /// whatever fingerprint already existed then. A fingerprint not in
    /// this set is "new", and gets exactly one confirmation poll before
    /// being added — so each distinct value is polled at most once, no
    /// matter how often `tick()` sees it again (including flapping back
    /// to an earlier value).
    private var fingerprintsSeen: [Provider: Set<String?>] = [:]
    /// When a provider entered `justConnected`, so `tick()` knows when
    /// `justConnectedDuration` has elapsed.
    private var justConnectedSince: [Provider: Date] = [:]
    /// The repeating ticker, only while at least one provider is
    /// `waitingForLogin` or `justConnected`. Stopped the moment none are
    /// (see `stopTickerIfIdle`) and restarted by the next `login()`.
    private var ticker: TickerToken?

    init(
        store: UsageStore,
        settings: AppSettings,
        launch: @escaping (LauncherCommand) -> Bool = { LoginLauncher.launch($0) },
        credentialFingerprint: @escaping (Provider) -> String?,
        clock: @escaping () -> Date = Date.init,
        tickInterval: TimeInterval = 5,
        scheduleTicker: @escaping (TimeInterval, @escaping () -> Void) -> TickerToken = AccountsModel.defaultScheduleTicker
    ) {
        self.store = store
        self.settings = settings
        self.launch = launch
        self.credentialFingerprint = credentialFingerprint
        self.clock = clock
        self.tickInterval = tickInterval
        self.scheduleTicker = scheduleTicker
    }

    deinit {
        ticker?.cancel()
    }

    func status(for provider: Provider) -> ConnectionState {
        switch provider {
        case .claude: return store.claudeConnection
        case .codex: return store.codexConnection
        }
    }

    func isDisabled(_ provider: Provider) -> Bool {
        settings.disabledProviders.contains(provider)
    }

    /// Opens `claude auth login` / `codex login` in Terminal and starts
    /// "ログイン待ち…": `tick()` (every `tickInterval`, driven by the
    /// production timer or manually in tests) checks the local
    /// credential fingerprint only, until it changes, then confirms with
    /// an API poll.
    func login(_ provider: Provider) {
        _ = launch(.login(provider))
        phase[provider] = .waitingForLogin(since: clock())
        fingerprintsSeen[provider] = [credentialFingerprint(provider)]
        justConnectedSince[provider] = nil
        startTickerIfNeeded()
    }

    /// TokenDock stops reading this provider; the CLI's own login is
    /// untouched. Also stops any in-flight "ログイン待ち…"/"✓ 接続しました"
    /// for it, since there's nothing left to confirm. `UsageStore` is
    /// updated by whoever mirrors `AppSettings.disabledProviders` into it
    /// (not here, to avoid a double call — see Task 1's
    /// `DockPanelController`).
    func disconnect(_ provider: Provider) {
        settings.disabledProviders.insert(provider)

        switch phase[provider] {
        case .waitingForLogin, .justConnected:
            phase[provider] = .idle
            fingerprintsSeen[provider] = nil
            justConnectedSince[provider] = nil
            stopTickerIfIdle()
        case .idle, .loginTimedOut, nil:
            break
        }
    }

    /// Removes the provider from `disabledProviders` and immediately
    /// triggers its next poll (still subject to that poll's own 429
    /// backoff) instead of waiting for the regular timer.
    func reconnect(_ provider: Provider) {
        settings.disabledProviders.remove(provider)
        switch provider {
        case .claude:
            Task { await store.pollClaudeAPI() }
        case .codex:
            Task { await store.pollCodexAPI() }
        }
    }

    /// "CLI からもログアウト…": only launches `claude auth logout` /
    /// `codex logout`. Doesn't touch `disabledProviders` or `phase` — the
    /// row simply shows "未ログイン" once the next poll picks that up.
    func logoutCLI(_ provider: Provider) {
        _ = launch(.logout(provider))
    }

    /// Advances the login-wait/just-connected state machine for every
    /// provider, then stops the ticker if nothing is left to watch.
    /// Called by the production timer every `tickInterval` seconds, and
    /// driven manually (no real timers) in tests.
    func tick() async {
        for provider in Provider.allCases {
            await tick(provider)
        }
        stopTickerIfIdle()
    }

    private func tick(_ provider: Provider) async {
        switch phase[provider] {
        case .waitingForLogin(let since):
            let now = clock()
            if now.timeIntervalSince(since) >= AccountsModel.loginTimeout {
                phase[provider] = .loginTimedOut
                fingerprintsSeen[provider] = nil
                return
            }
            let current = credentialFingerprint(provider)
            var seen = fingerprintsSeen[provider] ?? []
            guard !seen.contains(current) else { return }
            seen.insert(current)
            fingerprintsSeen[provider] = seen
            await confirmConnection(provider)

        case .justConnected:
            guard let since = justConnectedSince[provider] else { return }
            if clock().timeIntervalSince(since) >= AccountsModel.justConnectedDuration {
                phase[provider] = .idle
                justConnectedSince[provider] = nil
            }

        case .idle, .loginTimedOut, nil:
            return
        }
    }

    /// One confirmation poll for a newly-seen fingerprint: respects the
    /// provider's existing backoff (it calls the same `pollClaudeAPI`/
    /// `pollCodexAPI` the regular timers use), then moves to
    /// `justConnected` if that poll found a connection.
    private func confirmConnection(_ provider: Provider) async {
        switch provider {
        case .claude: await store.pollClaudeAPI()
        case .codex: await store.pollCodexAPI()
        }

        guard case .waitingForLogin = phase[provider] else { return }
        if status(for: provider) == .connected {
            phase[provider] = .justConnected
            justConnectedSince[provider] = clock()
        }
    }

    private func startTickerIfNeeded() {
        guard ticker == nil else { return }
        ticker = scheduleTicker(tickInterval) { [weak self] in
            Task { @MainActor [weak self] in await self?.tick() }
        }
    }

    /// Stops and releases the ticker once no provider is `waitingForLogin`
    /// or `justConnected` anymore, so an idle `AccountsModel` holds no
    /// repeating timer. `login()` starts a fresh one on its next call.
    private func stopTickerIfIdle() {
        let anyActive = Provider.allCases.contains { provider in
            switch phase[provider] {
            case .waitingForLogin, .justConnected: return true
            case .idle, .loginTimedOut, nil: return false
            }
        }
        guard !anyActive else { return }
        ticker?.cancel()
        ticker = nil
    }

    nonisolated static func defaultScheduleTicker(_ interval: TimeInterval, _ fire: @escaping () -> Void) -> TickerToken {
        let timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { _ in fire() }
        timer.tolerance = 1
        return timer
    }
}

// MARK: - Default `credentialFingerprint`

extension AccountsModel {
    /// A cheap, local, no-network signature of a provider's saved
    /// credentials, for production wiring: `nil` when there's nothing
    /// saved, otherwise a short string that changes whenever the
    /// credentials themselves do (so `tick()` can tell "still waiting" and
    /// "just got signed in" apart without reading any token data).
    ///
    /// Never prompts: the Keychain lookup asks for attributes only (no
    /// `kSecReturnData`) and skips the authentication UI outright,
    /// treating a resulting `errSecInteractionNotAllowed` as "something is
    /// there" (a fixed, stable fingerprint) rather than re-prompting or
    /// treating it as "not logged in".
    static func defaultCredentialFingerprint(_ provider: Provider) -> String? {
        switch provider {
        case .claude: return claudeCredentialFingerprint()
        case .codex: return codexCredentialFingerprint()
        }
    }

    private static func claudeCredentialFingerprint() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "Claude Code-credentials",
            kSecReturnAttributes as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
            kSecUseAuthenticationUI as String: kSecUseAuthenticationUISkip
        ]
        var item: CFTypeRef?
        switch SecItemCopyMatching(query as CFDictionary, &item) {
        case errSecSuccess:
            guard let attributes = item as? [String: Any],
                  let modificationDate = attributes[kSecAttrModificationDate as String] as? Date else {
                return "present"
            }
            return "present:\(modificationDate.timeIntervalSinceReferenceDate)"
        case errSecInteractionNotAllowed:
            // Locked, but something is there: a stable, non-nil value so
            // "a login happened" (nil -> non-nil) is still detected, even
            // though we can't see it change again while locked.
            return "locked"
        default:
            return nil
        }
    }

    /// `auth.json`'s modification date plus whether it currently holds
    /// usable ChatGPT tokens (never the tokens themselves) — so a login
    /// (file rewritten with tokens) and a logout (file rewritten without
    /// them) both change the fingerprint, even if by coincidence the
    /// mtime didn't.
    private static func codexCredentialFingerprint(url: URL = CodexUsageAPIReader.defaultAuthURL) -> String? {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
              let modificationDate = attrs[.modificationDate] as? Date else {
            return nil
        }
        let hasTokens: Bool
        if let data = try? Data(contentsOf: url), case .credentials = CodexUsageAPIReader.parseAuth(data) {
            hasTokens = true
        } else {
            hasTokens = false
        }
        return "mtime:\(modificationDate.timeIntervalSinceReferenceDate)|tokens:\(hasTokens)"
    }
}
