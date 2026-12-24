import Foundation

// Load the shipped resources with the production path, in a disposable
// process. Never start the actual agent, Finder extension or launcher.
@main
enum BundleCheck {
    static func main() throws {
        let language = AppLanguage(rawValue: CommandLine.arguments[1])!
        let url = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let product = Bundle(url: url)!
        let info = product.infoDictionary ?? [:]
        let declared = info["CFBundleLocalizations"] as? [String] ?? []
        precondition(Set(declared) == Set(AppLanguage.allCases.map(\.rawValue)))
        precondition(info["CFBundleDevelopmentRegion"] as? String == "en")
        let target: TextKey
        switch product.bundleIdentifier {
        case "local.guilan.Recents": target = .appName
        case "local.guilan.Recents.StartCurrent": target = .startName
        case "local.guilan.Recents.FinderMenu": target = .finderName
        default: fatalError("Unexpected identity")
        }
        precondition(Strings.shared.current == .english && tr(.appName) == "Incognito Island")
        precondition(tr(.exclude) == "Exclude from Recents")
        let baseName = tr(target)
        precondition(info["CFBundleDisplayName"] as? String == baseName)
        precondition(url.deletingPathExtension().lastPathComponent == baseName)
        precondition(product.executableURL?.lastPathComponent == baseName)
        precondition(FileManager.default.isExecutableFile(atPath: product.executableURL!.path))

        Strings.shared.use(language)
        let catalog = Strings.catalog(language)
        precondition(Set(catalog.keys) == Set(TextKey.allCases.map(\.rawValue)))
        for key in TextKey.allCases { precondition(tr(key) == catalog[key.rawValue]) }
        let expected = tr(target)
        for bundle in [Bundle.main, product] {
            let display = bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            precondition(display == expected, "Expected \(expected) for \(language.rawValue), found \(display ?? "missing")")
            guard let short = bundle.localizedInfoDictionary?["CFBundleName"] as? String else {fatalError("Missing localized bundle name")}
            precondition(!short.isEmpty && short.count <= 15)
        }
        if target == .appName {
            let service = (info["NSServices"] as! [[String:Any]])[0]
            precondition(service["NSPortName"] as? String == baseName)
            precondition((service["NSMenuItem"] as? [String:String])?["default"] == MenuAction.service)
            precondition(product.localizedString(forKey: MenuAction.service, value: nil, table: "ServicesMenu") == tr(.serviceTitle))
        }
        Strings.shared.use(.english)
        precondition(tr(.restore) == "Restore in Place")
        print("Verified", language.rawValue, expected, "·", catalog.count, "strings")
    }
}
