import SwiftUI

/// A month-tokens tile: one slot appended after the gauge slots, showing
/// this month's total token usage for one provider. The compact number
/// above a single "Claude Token" / "Codex Token" line, centered in the
/// slot in either orientation. Missing data shows "–" instead of a number.
struct MonthTileView: View {
    let provider: Provider
    let total: Int?
    var scale: CGFloat = 1.0

    private var valueText: String {
        guard let total else { return "–" }
        return TokenFormatter.compact(total)
    }

    var body: some View {
        VStack(spacing: 4) {
            Text(valueText)
                .font(.system(size: 15 * scale, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            Text("\(provider.displayName) Token")
                .font(.system(size: 9 * scale, weight: .semibold))
                .foregroundColor(.secondary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
