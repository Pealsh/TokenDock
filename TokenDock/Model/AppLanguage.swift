import Foundation

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case japanese = "ja"

    var name: String {
        switch self {
        case .english: return "English"
        case .japanese: return "日本語"
        }
    }

    private static let englishBundle = Bundle.main.url(forResource: "en", withExtension: "lproj")
        .flatMap { Bundle(url: $0) }

    /// Existing Japanese copy doubles as the lookup key and Japanese fallback.
    /// Use the chosen language independently of the macOS language preference.
    func text(_ key: String, _ arguments: CVarArg...) -> String {
        let translated = self == .english
            ? Self.englishBundle?.localizedString(forKey: key, value: key, table: "TokenDockUI") ?? key
            : key
        guard !arguments.isEmpty else { return translated }
        return String(format: translated, locale: Locale(identifier: rawValue), arguments: arguments)
    }
}
