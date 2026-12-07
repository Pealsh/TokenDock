import Foundation

/// Per-provider connection state, shown in the right-click menu's top
/// "接続" section. Derived from the provider's last API read (never from
/// the log/file fallback, since that can't tell "not logged in" apart
/// from "never ran").
enum ConnectionState: Equatable {
    /// No API read has completed yet.
    case checking
    case connected
    case notLoggedIn
    /// The Keychain denied access (not simply "no item found").
    case keychainDenied
    /// Any other failure (network, malformed response, HTTP error, ...),
    /// carrying the reader's explicit reason so the menu can say why.
    case error(APIFailure)
}

extension ConnectionState {
    /// Maps an API read to the menu's state. Keychain denial comes only
    /// from the reader's explicit `failure`, never from the backoff length.
    /// A `.corrupt` read always comes with a `failure` from the readers in
    /// practice; the `.network` fallback only guards a missing one.
    static func from(result: ReadResult, failure: APIFailure?) -> ConnectionState {
        switch result {
        case .gauges:
            return .connected
        case .missing:
            return .notLoggedIn
        case .corrupt:
            guard let failure else { return .error(.network) }
            return failure == .keychainDenied ? .keychainDenied : .error(failure)
        }
    }

    /// The menu's disabled info line, e.g. "Claude  ● 接続済み" or
    /// "Claude  △ 接続エラー（取得制限中・あと 3 分）". `now`/`apiSkipUntil` only
    /// matter for `.error(.http(429))`, to show the remaining backoff.
    func infoLine(provider: Provider, now: Date = Date(), apiSkipUntil: Date? = nil, language: AppLanguage = .japanese) -> String {
        "\(provider.displayName)  \(symbol) \(label(now: now, apiSkipUntil: apiSkipUntil, language: language))"
    }

    private var symbol: String {
        switch self {
        case .checking: return "…"
        case .connected: return "●"
        case .notLoggedIn: return "○"
        case .keychainDenied, .error: return "△"
        }
    }

    private func label(now: Date, apiSkipUntil: Date?, language: AppLanguage) -> String {
        guard let detail = secondaryDetail(now: now, apiSkipUntil: apiSkipUntil, language: language) else {
            return language.text(title)
        }
        return language.text("接続エラー（%@）", detail)
    }

    /// Short status word for the Accounts tab's row, without the
    /// parenthesized detail that `infoLine` folds in — that's
    /// `secondaryDetail` below, shown on its own small line.
    var title: String {
        switch self {
        case .checking: return "確認中"
        case .connected: return "接続済み"
        case .notLoggedIn: return "未ログイン"
        case .keychainDenied: return "キーチェーンの許可が必要"
        case .error: return "接続エラー"
        }
    }

    /// The small secondary line under an error row's title (e.g.
    /// "取得制限中・あと 3 分"), `nil` when the state has nothing extra to
    /// explain (including `.keychainDenied`, whose `title` already says
    /// everything there is to say).
    func secondaryDetail(now: Date = Date(), apiSkipUntil: Date? = nil, language: AppLanguage = .japanese) -> String? {
        guard case .error(let failure) = self else { return nil }
        return reason(for: failure, now: now, apiSkipUntil: apiSkipUntil, language: language)
    }

    private func reason(for failure: APIFailure, now: Date, apiSkipUntil: Date?, language: AppLanguage) -> String {
        switch failure {
        case .http(401):
            return language.text("認証切れ・HTTP 401")
        case .http(429):
            if let apiSkipUntil {
                let remaining = apiSkipUntil.timeIntervalSince(now)
                if remaining > 0 {
                    let minutes = Int((remaining / 60).rounded(.up))
                    return language.text("取得制限中・あと %ld 分", minutes)
                }
            }
            return language.text("取得制限中")
        case .http(let code):
            return "HTTP \(code)"
        case .network:
            return language.text("通信できません")
        case .decode:
            return language.text("応答を読めません")
        case .expired:
            return language.text("ログインの期限切れ")
        case .unreadable:
            return language.text("読み込めません")
        case .keychainDenied:
            // Unreachable from `from(result:failure:)`, which maps this to
            // `.keychainDenied` before an `.error` is ever constructed.
            return language.text("キーチェーンの許可が必要")
        }
    }
}
