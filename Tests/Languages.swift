import AppKit
import Foundation

enum LanguageChecks {
    @MainActor static func run() throws -> Int {
        let suite = "local.guilan.tests." + UUID().uuidString
        let preferences = UserDefaults(suiteName: suite)!
        let dir = FileManager.default.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("IncognitoIsland-i18n-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at:dir,withIntermediateDirectories:false)
        defer {
            try? FileManager.default.removeItem(at:dir)
            preferences.removePersistentDomain(forName:suite)
            Strings.shared.use(.english)
        }
        var total = 0
        func check(_ value:Bool, _ label:String) throws {
            guard value else {throw UserIssue("FAIL " + label)}
            print("OK",label)
            total += 1
        }
        preferences.set(["zh-Hans"], forKey:"AppleLanguages")
        try check(AppLanguage.saved(in:preferences) == .english,"The first launch defaults to English regardless of system language")
        preferences.set("unknown",forKey:AppLanguage.preference)
        try check(AppLanguage.saved(in:preferences) == .english,"Unknown language preferences fall back to English")
        preferences.set("名称",forKey:"IslandOrder")
        let engine = NativeEngine(base:dir.appendingPathComponent("Rules",isDirectory:true))
        let host = AppDelegate(engine:engine,defaults:preferences)
        try check(host.model.order == .name && ViewOrder.stored("类型") == .kind && ViewOrder.stored("添加时间") == .added,"3.2 sort preferences carry over")
        let menu = engine.store.bridge
        try menu.prepare()
        try menu.saveLanguage(.english)
        host.chooseLanguage(.japanese)
        try check(host.model.language == .english && menu.readLanguage() == .english,"Language changes require an unlocked panel")
        let pdf = dir.appendingPathComponent("Papers.pdf")
        try Data("language test".utf8).write(to:pdf)
        let sample = try engine.perform(.privateFile,urls:[pdf])
        try check(sample.count == 1 && sample.issues.isEmpty,"Temporary file can be excluded before changing language")
        host.access.present()
        host.model.items = sample.state.entries
        host.model.filter = .pdf
        host.model.query = "Pap"
        host.model.selectAll()
        let selected = host.model.selection
        let raw = try Data(contentsOf:engine.store.url)
        let english = Strings.catalog(.english)
        let all = Set(TextKey.allCases.map(\.rawValue))
        let languages = AppLanguage.allCases
        try check(english.count >= 180 && Set(english.keys) == all,"English includes every typed string")
        try check(languages.count == 8 && Set(languages.map(\.name)).count == languages.count,"Eight identifiable languages")
        let names: [AppLanguage:String] = [
            .english: "Incognito Island", .simplified: "无痕岛", .traditional: "無痕島",
            .japanese: "おしのび島", .korean: "시크릿 섬", .german: "Inkognito-Insel",
            .french: "L’Île discrète", .spanish: "Isla de incógnito"
        ]
        try check(Set(names.values).count == languages.count, "Each translation has a distinct product name")
        let tokens = try NSRegularExpression(pattern:"\\{[0-9]+\\}")
        func placeholders(_ value: String) -> [String] {
            let text = value as NSString
            return tokens.matches(in:value,range:NSRange(location:0,length:text.length)).map{text.substring(with:$0.range)}.sorted()
        }
        for language in languages {
            let name = language.rawValue
            let dict = Strings.catalog(language)
            try check(Set(dict.keys) == all && dict.values.allSatisfy { !$0.isEmpty },"Full catalog " + name)
            try check(all.allSatisfy { placeholders(english[$0]!) == placeholders(dict[$0]!) },"All numbered placeholders match " + name)
            host.chooseLanguage(language)
            host.queue.sync {}
            try check(Strings.shared.current == language && host.model.language == language && AppLanguage.saved(in:preferences) == language,"Switch and remember " + name)
            try check(menu.readLanguage() == language && menu.readSnapshot()?.state(of:pdf) == .incognito,"Finder reads the preference independently of file states " + name)
            try check(tr(.appName) == names[language], "Native product name " + name)
            let localName = tr(.appName)
            try check([TextKey.startName,.finderName,.serviceTitle,.statusA11y,.locked,.quit].allSatisfy {
                tr($0).localizedCaseInsensitiveContains(localName)
            }, "Status, lock, service, launcher, menu and exit names agree " + name)
            try check(dict.values.allSatisfy {
                !$0.contains("GuiLan") && !$0.contains("归览") && !$0.contains("歸覽")
            }, "No obsolete product names in interface strings " + name)
            let popUp = host.languageChoices()
            try check(popUp.items.filter { $0.state == .on }.map(\.title) == [language.name] && popUp.items.map(\.title) == languages.map(\.name),"Exactly one language marked in the native menu " + name)
            let sorting = host.sortChoices()
            try check(sorting.items.map(\.title) == [dict["byDate"]!, dict["byName"]!, dict["byType"]!]
                && sorting.items.filter { $0.state == .on }.map(\.title) == [dict["byName"]!],
                "Native sort menu uses the translated labels and keeps the old preference " + name)
            try check(selectionCount(1) == tr(.selectedOne, 1) && selectionCount(1, of: 8) == tr(.selectionOne, 1, 8)
                && selectionCount(2, of: 8) == tr(.selection, 2, 8) && selectionCount(0) == tr(.selected, 0),
                "Singular and plural selections " + name)
            try check(resultMessage(restored: false, count: 1) == tr(.excludedOne, 1)
                && resultMessage(restored: true, count: 1) == tr(.restoredOne, 1)
                && resultMessage(restored: false, count: 2) == tr(.excluded, 2)
                && resultMessage(restored: true, count: 2) == tr(.restored, 2),
                "Singular and plural actions " + name)
            let item = IslandFinderSync.render(MenuChoice(action:.privateFile,urls:[pdf],total:1),for:host)
            try check(item.title == dict["exclude"]! + "…" && MenuAction.undoPrivate.name == dict["undo"],"Finder actions localized " + name)
            try check(ContentKind.folder.label == dict["folders"] && ViewOrder.name.label == dict["byName"] && tr(.appName) == dict["appName"],"Panel filters and sorting localized " + name)
            try check(tr(.selection,2,61).contains("61") && tr(.selection,2,61).contains("2") && !tr(.selection,2,61).contains("{"),"Selection counts interpolate " + name)
            try check(host.model.selection == selected && host.model.selected.multiple && host.model.query == "Pap" && host.model.filter == .pdf && host.model.displayed.count == 1,"Switch preserves search and selection " + name)
            try check(try Data(contentsOf:engine.store.url) == raw && Data(contentsOf:pdf) == Data("language test".utf8),"Switch leaves original and journal untouched " + name)
            let relaunched = AppDelegate(engine:engine,defaults:preferences)
            try check(relaunched.model.language == language && Strings.shared.current == language, "Relaunch applies saved language " + name)
        }
        try menu.publish(SelectionSnapshot.locked)
        try check(menu.readSnapshot()?.states == SelectionSnapshot.locked && menu.readLanguage() == languages.last,"Lock state contains no filenames or counts")
        host.access.close()
        host.chooseLanguage(.korean)
        try check(Strings.shared.current == languages.last,"Late commands cannot change a closed panel")
        let restored = try engine.perform(.undoPrivate,urls:[pdf])
        try check(restored.count == 1 && restored.issues.isEmpty && !FileManager.default.fileExists(atPath:sample.state.entries[0].protected.path),"Mixed-language workflow restores in place")
        return total
    }
}
