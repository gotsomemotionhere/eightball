import Foundation

/// English keys stay unchanged in the task reader. Translate only for display,
/// so changing the menu language never interrupts a task or a prediction.
enum MenuLanguage: Int, CaseIterable {
    case english, russian
    var name: String { self == .english ? "English" : "Русский" }

    static func saved(in defaults: UserDefaults = .standard) -> Self {
        Self(rawValue: defaults.integer(forKey: "menuLanguage")) ?? .english
    }

    func save(in defaults: UserDefaults = .standard) {
        defaults.set(rawValue, forKey: "menuLanguage")
    }

    private static let ru = Bundle.main.url(forResource: "ru", withExtension: "lproj")
        .flatMap(Bundle.init(url:))

    func callAsFunction(_ key: String) -> String {
        self == .russian ? Self.ru?.localizedString(forKey: key, value: key, table: nil) ?? key : key
    }
}
