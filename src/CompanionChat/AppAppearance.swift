import AppKit

enum AppAppearance: String, CaseIterable {
    case system
    case light
    case dark

    private static let preferenceKey = "appAppearance"

    var title: String {
        switch self {
        case .system: return L10n.text("Как в системе")
        case .light: return L10n.text("Светлая")
        case .dark: return L10n.text("Тёмная")
        }
    }

    static func selected(in defaults: UserDefaults) -> Self {
        defaults.string(forKey: preferenceKey).flatMap(Self.init(rawValue:)) ?? .system
    }

    @MainActor
    func set(in defaults: UserDefaults) {
        defaults.set(rawValue, forKey: Self.preferenceKey)
        apply()
    }

    @MainActor
    func apply() {
        switch self {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }
}
