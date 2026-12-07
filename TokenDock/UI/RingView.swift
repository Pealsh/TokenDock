import SwiftUI

/// A single gauge ring (Apple Watch Activity ring style, 2026-12-06 tidy-up
/// revision): a 40pt diameter ring, 6pt round-capped stroke, drawn
/// clockwise from 12 o'clock, filled with a same-hue angular gradient
/// (lighter at the start, full color at the end). No arrow. Center is
/// transparent (the glass bar shows through) and holds only the number.
/// `gauge == nil` renders a grey ring with a "–" placeholder. Below the
/// ring is a single "<provider> <window>" line (2026-12-06 simplification);
/// the reset time moved to the hover detail only. Same stacked layout
/// (ring above, line below) for vertical and horizontal bars.
struct RingView: View {
    let slot: GaugeSlot
    let now: Date
    let isHovered: Bool
    var scale: CGFloat = 1.0

    private static let diameter: CGFloat = 40
    private static let lineWidth: CGFloat = 6

    private var diameter: CGFloat { Self.diameter * scale }
    private var lineWidth: CGFloat { Self.lineWidth * scale }

    private var remaining: Double? {
        slot.gauge?.remainingPercent(now: now)
    }

    /// The whole number shown in the ring's center (rounded down).
    static func displayedRemaining(_ remaining: Double) -> Int {
        Int(remaining.rounded(.down))
    }

    /// The color level for the ring, from the same rounded-down value as
    /// the number, so a ring reading "50" is never green.
    static func level(forRemaining remaining: Double) -> GaugeLevel {
        GaugeLevel.forRemaining(Double(displayedRemaining(remaining)))
    }

    private var color: Color {
        guard let remaining else { return Color(nsColor: .systemGray) }
        switch Self.level(forRemaining: remaining) {
        case .green: return .green
        case .yellow: return .yellow
        case .orange: return .orange
        case .red: return .red
        }
    }

    var body: some View {
        VStack(spacing: 4) {
            ringView
            labelText
        }
    }

    private var ringView: some View {
        ring
            .frame(width: diameter, height: diameter)
            .scaleEffect(isHovered ? 1.08 : 1.0)
            .animation(.easeInOut(duration: 0.15), value: isHovered)
    }

    private var ring: some View {
        ZStack {
            Circle()
                .stroke(color.opacity(0.2), lineWidth: lineWidth)

            if let remaining, remaining > 0 {
                Circle()
                    .trim(from: 0, to: remaining / 100)
                    .stroke(
                        AngularGradient(
                            gradient: Gradient(colors: [color.opacity(0.7), color]),
                            center: .center,
                            startAngle: .degrees(0),
                            endAngle: .degrees(360 * remaining / 100)
                        ),
                        style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
            }

            centerLabel
        }
    }

    @ViewBuilder
    private var centerLabel: some View {
        if let remaining {
            Text("\(Self.displayedRemaining(remaining))")
                .font(.system(size: 13 * scale, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundColor(.primary)
        } else {
            Text("–")
                .font(.system(size: 13 * scale, weight: .bold, design: .rounded))
                .foregroundColor(.primary)
        }
    }

    /// The single line under the ring: "<provider> <window>", e.g.
    /// "Claude 5h" / "Claude Week" / "Codex 30d". Reset time is no longer
    /// shown on the bar itself (it stays in the hover detail).
    private var labelText: some View {
        Text(slot.detailTitle)
            .font(.system(size: 9 * scale, weight: .semibold))
            .foregroundColor(.secondary)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .fixedSize(horizontal: false, vertical: true)
    }
}
