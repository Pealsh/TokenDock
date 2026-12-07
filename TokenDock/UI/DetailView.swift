import SwiftUI

/// The hover detail popover shown inside the bar: gauge title + used % /
/// absolute reset time / relative update time, or just the title and an
/// explanatory message when the gauge is nil (not yet read / data missing).
/// Purely transparent SwiftUI content — the Liquid Glass background lives
/// at the AppKit level (`NSGlassEffectView`, see `DockPanelController`).
struct DetailView: View {
    let slot: GaugeSlot
    let now: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            if let gauge = slot.gauge {
                Text(Self.usedText(gauge, title: slot.detailTitle, now: now))
                    .font(.headline)
                    .foregroundColor(.primary)
                Text(Self.resetText(gauge, now: now, calendar: .current))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
                Text(ResetFormatter.updatedAgo(gauge.updatedAt, now: now))
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            } else {
                Text(slot.detailTitle)
                    .font(.headline)
                    .foregroundColor(.primary)
                Text(slot.message ?? "")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
        .fontDesign(.rounded)
        .padding(12)
        .fixedSize()
    }

    /// "<title> 使用N%". Once the reset time has passed the stored value is
    /// stale (the window has been refilled), so it reads 使用0%.
    static func usedText(_ gauge: Gauge, title: String, now: Date) -> String {
        let used = now >= gauge.resetsAt ? 0 : Int(gauge.usedPercent.rounded())
        return "\(title) 使用\(used)%"
    }

    /// The absolute reset time, or リセット済み once it has passed.
    static func resetText(_ gauge: Gauge, now: Date, calendar: Calendar) -> String {
        now >= gauge.resetsAt ? "リセット済み" : ResetFormatter.absolute(gauge.resetsAt, calendar: calendar)
    }
}
