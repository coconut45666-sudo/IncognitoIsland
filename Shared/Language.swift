import Foundation

enum AppLanguage: String, CaseIterable {
    case english = "en"
    case simplified = "zh-Hans"
    case traditional = "zh-Hant"
    case japanese = "ja"
    case korean = "ko"
    case german = "de"
    case french = "fr"
    case spanish = "es"

    // Keep the existing preference key so upgrades retain the selected language.
    static let preference = "GuiLanLanguage"
    static func saved(in defaults: UserDefaults) -> AppLanguage {
        AppLanguage(rawValue: defaults.string(forKey: preference) ?? "") ?? .english
    }

    var name: String {
        switch self {
        case .english: return "English"
        case .simplified: return "简体中文"
        case .traditional: return "繁體中文"
        case .japanese: return "日本語"
        case .korean: return "한국어"
        case .german: return "Deutsch"
        case .french: return "Français"
        case .spanish: return "Español"
        }
    }

    var locale: Locale { Locale(identifier: rawValue) }
    var usesComma: Bool { self == .french || self == .spanish || self == .german }
}

// A single application preference drives SwiftUI, AppKit, dialogs and worker
// errors. Never change global macOS preferences or rewrite the file journal.
final class Strings {
    static let shared = Strings()
    private let lock = NSLock()
    private var selected: AppLanguage = .english

    static func catalog(_ language: AppLanguage) -> [String:String] {
        #if ISLAND_FIXTURE
        let base = URL(fileURLWithPath: FileManager.default.currentDirectoryPath, isDirectory: true)
            .appendingPathComponent("Localization", isDirectory: true)
        #else
        guard let base = Bundle.main.resourceURL else { return [:] }
        #endif
        let url = base.appendingPathComponent(language.rawValue + ".lproj", isDirectory: true)
            .appendingPathComponent("Localizable.strings")
        guard let data = try? Data(contentsOf: url),
              let strings = try? PropertyListSerialization.propertyList(from:data, format:nil) as? [String:String]
        else { return [:] }
        return strings
    }

    private let fallback: [String:String]
    private var table: [String:String]
    init() {
        let english = Self.catalog(.english)
        fallback = english
        table = english
    }

    var current: AppLanguage {
        lock.lock()
        defer { lock.unlock() }
        return selected
    }

    func use(_ language: AppLanguage) {
        if current == language { return }
        let values = language == .english ? fallback : Self.catalog(language)
        lock.lock()
        selected = language
        table = values
        lock.unlock()
    }

    func value(_ key: TextKey) -> String {
        lock.lock()
        defer { lock.unlock() }
        return table[key.rawValue] ?? fallback[key.rawValue] ?? key.rawValue
    }
}

func tr(_ key: TextKey, _ arguments: CustomStringConvertible...) -> String {
    var value = Strings.shared.value(key)
    for (index, arg) in arguments.enumerated() {
        value = value.replacingOccurrences(of: "{\(index)}", with: arg.description)
    }
    return value
}

func itemCount(_ count: Int) -> String {
    count == 1 ? tr(.oneItem) : tr(.items, count)
}

func selectionCount(_ count: Int, of total: Int? = nil) -> String {
    if let total {
        return tr(count == 1 ? .selectionOne : .selection, count, total)
    }
    return tr(count == 1 ? .selectedOne : .selected, count)
}

func resultMessage(restored: Bool, count: Int) -> String {
    if restored { return tr(count == 1 ? .restoredOne : .restored, count) }
    return tr(count == 1 ? .excludedOne : .excluded, count)
}
