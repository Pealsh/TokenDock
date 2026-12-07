import SwiftUI

/// Which kind of slot the shared detail popover is currently showing: a
/// gauge ring, or one of the trailing month-tokens tiles.
enum DetailContent {
    case gauge(GaugeSlot)
    case month(MonthlyDetailData)
}

/// The data behind a month-tokens tile's hover detail: Claude's (reusing
/// `MonthlyUsage`/`TokenCount`) or Codex's (`CodexMonthlyUsage`/
/// `CodexTokenCount`), since the two token breakdowns don't share a type.
enum MonthlyDetailData {
    case claude(MonthlyUsage?)
    case codex(CodexMonthlyUsage?)
}

/// Picks the right detail view for `content`. `DockPanelController` hosts
/// exactly one of these so the detail popover's AppKit panel doesn't need
/// to know which kind of slot it's showing.
struct DetailContainerView: View {
    let content: DetailContent
    let now: Date
    var language: AppLanguage = .english

    var body: some View {
        switch content {
        case .gauge(let slot):
            DetailView(slot: slot, now: now, language: language)
        case .month(let data):
            MonthDetailView(data: data, now: now, language: language)
        }
    }
}

struct MonthDetailView: View {
    let data: MonthlyDetailData
    let now: Date
    let language: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            switch data {
            case .claude(let monthly):
                claudeBody(monthly)
            case .codex(let monthly):
                codexBody(monthly)
            }
        }
        .fontDesign(.rounded)
        .padding(12)
        .fixedSize()
    }

    @ViewBuilder
    private func claudeBody(_ monthly: MonthlyUsage?) -> some View {
        if let monthly {
            Text(language.text("%@ 今月 %@ トークン", "Claude", TokenFormatter.compact(monthly.tokens.total)))
                .font(.headline)
                .foregroundColor(.primary)
            let cache = monthly.tokens.cacheCreation + monthly.tokens.cacheRead
            Text(language.text("入力 %@・出力 %@・キャッシュ %@", TokenFormatter.compact(monthly.tokens.input), TokenFormatter.compact(monthly.tokens.output), TokenFormatter.compact(cache)))
                .font(.subheadline)
                .foregroundColor(.secondary)
            Text(ResetFormatter.updatedAgo(monthly.updatedAt, now: now, language: language))
                .font(.subheadline)
                .foregroundColor(.secondary)
        } else {
            Text(language.text("%@ 今月のトークン", "Claude"))
                .font(.headline)
                .foregroundColor(.primary)
            Text(language.text("Claude Code のログがありません"))
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }

    @ViewBuilder
    private func codexBody(_ monthly: CodexMonthlyUsage?) -> some View {
        if let monthly {
            Text(language.text("%@ 今月 %@ トークン", "Codex", TokenFormatter.compact(monthly.tokens.total)))
                .font(.headline)
                .foregroundColor(.primary)
            Text(language.text("入力 %@・出力 %@・キャッシュ %@", TokenFormatter.compact(monthly.tokens.input), TokenFormatter.compact(monthly.tokens.output), TokenFormatter.compact(monthly.tokens.cached)))
                .font(.subheadline)
                .foregroundColor(.secondary)
            Text(ResetFormatter.updatedAgo(monthly.updatedAt, now: now, language: language))
                .font(.subheadline)
                .foregroundColor(.secondary)
        } else {
            Text(language.text("%@ 今月のトークン", "Codex"))
                .font(.headline)
                .foregroundColor(.primary)
            Text(language.text("Codex のログがありません"))
                .font(.subheadline)
                .foregroundColor(.secondary)
        }
    }
}
