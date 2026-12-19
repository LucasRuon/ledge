import Foundation

/// Interface language: follow macOS, or force English / Portuguese (Brazil).
/// The choice is stored as this app's own `AppleLanguages`, which macOS applies on next launch.
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, english = "en", portuguese = "pt-BR"
    var id: String { rawValue }

    /// Language the running process resolved at launch.
    static let current = AppLanguage.system.resolve(Bundle.main.preferredLocalizations)

    var title: String {
        switch self {
        case .system: String(localized: "Same as macOS")
        case .english: "English"
        case .portuguese: "Português (Brasil)"
        }
    }

    func resolve(_ preferences: [String]) -> AppLanguage {
        guard self == .system else { return self }
        let supported = [Self.english.rawValue, Self.portuguese.rawValue]
        let preferred = Bundle.preferredLocalizations(from: supported, forPreferences: preferences)
        return preferred.first == Self.portuguese.rawValue ? .portuguese : .english
    }

    /// Reads only this app's domain; the merged view would include the global language list.
    static func saved(in defaults: UserDefaults = .standard) -> AppLanguage {
        let domain = Bundle.main.bundleIdentifier ?? "io.github.lucasruon.ledge"
        let languages = defaults.persistentDomain(forName: domain)?["AppleLanguages"] as? [String]
        return languages?.first.flatMap(AppLanguage.init(rawValue:)) ?? .system
    }

    func save(in defaults: UserDefaults = .standard) {
        if self == .system {
            defaults.removeObject(forKey: "AppleLanguages")
        } else {
            defaults.set([rawValue], forKey: "AppleLanguages")
        }
    }

    /// True when saving this choice changes the language actually shown.
    var requiresRelaunch: Bool {
        let global = UserDefaults.standard.persistentDomain(forName: UserDefaults.globalDomain)
        let languages = global?["AppleLanguages"] as? [String] ?? []
        return resolve(languages) != Self.current
    }
}
