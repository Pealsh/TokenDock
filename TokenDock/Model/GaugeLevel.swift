import Foundation

enum GaugeLevel: Equatable {
    case green
    case yellow
    case orange
    case red

    static func forRemaining(_ remaining: Double) -> GaugeLevel {
        if remaining > 50 {
            return .green
        } else if remaining > 10 {
            return .yellow
        } else if remaining > 5 {
            return .orange
        } else {
            return .red
        }
    }
}
