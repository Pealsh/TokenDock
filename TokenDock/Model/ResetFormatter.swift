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

    static func absolute(_ resetsAt: Date, calendar: Calendar, language: AppLanguage = .japanese) -> String {
        let components = calendar.dateComponents([.month, .day, .hour, .minute], from: resetsAt)
        let month = components.month ?? 0
        let day = components.day ?? 0
        let hour = components.hour ?? 0
        let minute = components.minute ?? 0

        return language.text("%d/%d %02d:%02d にリセット", month, day, hour, minute)
    }

    static func updatedAgo(_ updatedAt: Date, now: Date, language: AppLanguage = .japanese) -> String {
        let seconds = Int(now.timeIntervalSince(updatedAt))

        if seconds < 60 {
            return language.text("たった今更新")
        } else if seconds < 3600 {
            return language.text("%ld分前に更新", seconds / 60)
        } else if seconds < 86400 {
            return language.text("%ld時間前に更新", seconds / 3600)
        } else {
            return language.text("%ld日前に更新", seconds / 86400)
        }
    }
}
