import Foundation

enum AppLanguage: String, CaseIterable {
    case system
    case russian = "ru"
    case english = "en"
    case german = "de"
    case french = "fr"
    case chinese = "zh-Hans"

    var chatGPTLocale: String {
        switch self {
        case .system, .english: return "en-US"
        case .russian: return "ru-RU"
        case .german: return "de-DE"
        case .french: return "fr-FR"
        case .chinese: return "zh-CN"
        }
    }

    var title: String {
        switch self {
        case .system: return L10n.text("Как в системе")
        case .russian: return "Русский"
        case .english: return "English"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .chinese: return "简体中文"
        }
    }

    static var selected: AppLanguage {
        get { UserDefaults.standard.string(forKey: "interfaceLanguage").flatMap(AppLanguage.init(rawValue:)) ?? .system }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "interfaceLanguage") }
    }

    static func systemLanguage(preferences: [String] = Locale.preferredLanguages) -> AppLanguage {
        for preference in preferences {
            let prefix = preference.split(whereSeparator: { $0 == "-" || $0 == "_" }).first?.lowercased()
            switch prefix {
            case "ru": return .russian
            case "en": return .english
            case "de": return .german
            case "fr": return .french
            case "zh": return .chinese
            default: continue
            }
        }
        return .english
    }
}

enum L10n {
    private static let catalogs: [AppLanguage: Bundle] = {
        var result: [AppLanguage: Bundle] = [:]
        for language in AppLanguage.allCases where language != .system {
            let url = Bundle.main.resourceURL?.appendingPathComponent("\(language.rawValue).lproj", isDirectory: true)
            result[language] = url.flatMap(Bundle.init(url:))
        }
        return result
    }()

    static var effectiveLanguage: AppLanguage {
        let selection = AppLanguage.selected
        return selection == .system ? AppLanguage.systemLanguage() : selection
    }

    static func text(_ key: String, _ arguments: CVarArg...) -> String {
        let language = effectiveLanguage
        let fallback = language == .russian ? key :
            (catalogs[.english]?.localizedString(forKey: key, value: key, table: nil) ?? key)
        let template = catalogs[language]?.localizedString(forKey: key, value: fallback, table: nil) ?? fallback
        return arguments.isEmpty ? template : String(format: template, locale: Locale(identifier: language.rawValue), arguments: arguments)
    }

    static func releaseNotes(for version: String) -> [String] {
        let fallback = catalogs[.english]?.localizedString(forKey: version, value: version, table: "WhatsNew") ?? version
        let notes = catalogs[effectiveLanguage]?.localizedString(forKey: version, value: fallback, table: "WhatsNew") ?? fallback
        return notes == version ? [] : notes.split(whereSeparator: \.isNewline).map(String.init)
    }
}
