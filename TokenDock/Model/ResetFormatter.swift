import Foundation

enum ResetFormatter {
    static func short(until resetsAt: Date, now: Date) -> String {
        let seconds = Int(resetsAt.timeIntervalSince(now))
        if seconds <= 0 {
            return "↻--"
        }

        let totalMinutes = seconds / 60
        let days = totalMinutes / (24 * 60)
        let hours = (totalMinutes % (24 * 60)) / 60
        let minutes = totalMinutes % 60

        if days > 0 {
            return "↻\(days)d\(hours)h"
        } else if hours > 0 {
            return "↻\(hours)h\(minutes)m"
        } else {
            return "↻\(minutes)m"
        }
    }

    static func absolute(_ resetsAt: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.month, .day, .hour, .minute], from: resetsAt)
        let month = components.month ?? 0
        let day = components.day ?? 0
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0

        return String(format: "%d/%d %02d:%02d にリセット", month, day, hour, minute)
    }

    static func updatedAgo(_ updatedAt: Date, now: Date) -> String {
        let seconds = Int(now.timeIntervalSince(updatedAt))

        if seconds < 60 {
            return "たった今更新"
        } else if seconds < 3600 {
            return "\(seconds / 60)分前に更新"
        } else if seconds < 86400 {
            return "\(seconds / 3600)時間前に更新"
        } else {
            return "\(seconds / 86400)日前に更新"
        }
    }
}
