import Foundation

// Built without GUILAN_FIXTURE. The executable lives inside a disposable app
// populated from each signed bundle after extraction, including the extension.
// This exercises production Bundle.main lookups without starting the real app.
@main
enum BundleCheck {
    static func main() throws {
        let info = Bundle.main.infoDictionary ?? [:]
        let locales = AppLanguage.allCases
        let keys = Set(TextKey.allCases.map(\.rawValue))
        let declared = info["CFBundleLocalizations"] as? [String] ?? []
        precondition(Set(declared) == Set(locales.map(\.rawValue)))
        precondition(info["CFBundleDevelopmentRegion"] as? String == "en")
        precondition(Strings.shared.current == .english && tr(.appName) == "GuiLan")
        precondition(tr(.exclude) == "Exclude from Recents")
        let hasServices = info["NSServices"] != nil
        for language in locales {
            Strings.shared.use(language)
            let catalog = Strings.catalog(language)
            precondition(Set(catalog.keys) == keys)
            for key in TextKey.allCases {
                precondition(tr(key) == catalog[key.rawValue])
            }
            if hasServices {
                let path = Bundle.main.resourceURL!.appendingPathComponent(language.rawValue + ".lproj/ServicesMenu.strings")
                let service = try PropertyListSerialization.propertyList(from: Data(contentsOf: path), format: nil) as? [String: String]
                precondition(service?[MenuAction.service] == tr(.serviceTitle))
            }
        }
        Strings.shared.use(.english)
        precondition(tr(.restore) == "Restore in Place")
        print("Verified packaged strings in", info["CFBundleName"] as? String ?? "", locales.count, "languages,", keys.count, "keys each")
    }
}
