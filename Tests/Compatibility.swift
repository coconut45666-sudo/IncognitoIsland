import Foundation
import Darwin

/// Exercise the exact old journal layout using only newly created temporary
/// files. No migration, directory rename, or enumeration of living records.
enum Compatibility {
    static func run() throws -> Int {
        let manager = FileManager.default
        let root = manager.temporaryDirectory.resolvingSymlinksInPath()
            .appendingPathComponent("IncognitoIsland-compat-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: root, withIntermediateDirectories: false)
        defer {try? manager.removeItem(at: root)}
        let engine = NativeEngine(base: root.appendingPathComponent("State", isDirectory: true))
        var checks = 0
        func verify(_ ok: Bool, _ title: String) throws {
            guard ok else {throw UserIssue("FAIL " + title)}
            print("OK", title)
            checks += 1
        }
        let oldFile = root.appendingPathComponent("Résumé 旧.pdf")
        let oldFolder = root.appendingPathComponent("Archive", isDirectory: true)
        let current = root.appendingPathComponent("同じ名前.txt")
        let sample = Data("Local compatibility sample".utf8)
        try manager.createDirectory(at: oldFolder, withIntermediateDirectories: false)
        let inside = oldFolder.appendingPathComponent("Read me.txt")
        for url in [oldFile, inside, current] {try sample.write(to:url)}
        try engine.store.prepare()
        var book = Rules.empty
        for url in [oldFile, oldFolder] {
            let oldPair = try NativePair(url, storage: .legacy)
            let item = try oldPair.plan(.incognito)
            book.entries.append(item)
            try engine.store.save(book)
            try oldPair.apply(item)
        }
        let raw = try Data(contentsOf: engine.store.url)
        let plist = try PropertyListSerialization.propertyList(from: raw, format: nil) as! [String: Any]
        let rows = plist["entries"] as! [[String:Any]]
        try verify(rows.count == 2 && rows.allSatisfy { $0["storage"] == nil }, "3.2 journal has no storage field")
        let loaded = try engine.store.load()
        try verify(loaded.entries.allSatisfy { $0.location == .legacy }, "Existing locations stay legacy")
        try verify(try Data(contentsOf: engine.store.url) == raw, "Opening an old journal is read-only")
        for item in loaded.entries {
            let checked = try NativePair(item.source).checkedURL(item)
            try verify(checked == item.protected && checked.deletingLastPathComponent().lastPathComponent == StorageFolder.legacy.rawValue, "Resolve old file or folder after upgrade")
        }
        let v33 = root.appendingPathComponent("Archived 3.3.pdf")
        try sample.write(to: v33)
        let oldPair = try NativePair(v33, storage: .version33)
        let oldEntry = try oldPair.plan(.incognito)
        book.entries.append(oldEntry)
        try engine.store.save(book)
        try oldPair.apply(oldEntry)
        let before = try Data(contentsOf: engine.store.url)
        let mixed = try engine.store.load()
        try verify(mixed.entries.last?.location == .version33 && oldEntry.protected.deletingLastPathComponent().lastPathComponent == "GuiLan.noindex", "3.3 records still point at their established location")
        try verify(try NativePair(v33).checkedURL(oldEntry) == oldEntry.protected && Data(contentsOf: v33) == sample, "3.3 link and original are accessible after the rename")
        try verify(try Data(contentsOf: engine.store.url) == before, "Reading the mixed legacy list leaves the journal unchanged")
        let report = try engine.perform(.privateFile, urls:[current])
        try verify(report.count == 1 && report.state.entries.count == 4, "Add a new item beside existing exclusions")
        let newest = report.state.match(current)!
        try verify(newest.location == .standard && newest.protected.deletingLastPathComponent().lastPathComponent == "IncognitoIsland.noindex", "New entries have a stable ASCII location")
        try verify(try Data(contentsOf:oldFile) == sample && Data(contentsOf:inside) == sample && Data(contentsOf:v33) == sample && Data(contentsOf:current) == sample, "All generations of links stay usable")
        let restarted = NativeEngine(base:engine.store.base)
        let fresh = try restarted.store.load()
        try verify(fresh.topLevel.map(\.location) == [.legacy,.legacy,.version33,.standard], "All storage formats survive a relaunch")
        var bad = rows[0]
        bad["storage"] = "../modified"
        let malicious = try PropertyListSerialization.data(fromPropertyList:bad,format:.binary,options:0)
        try verify((try? PropertyListDecoder().decode(Entry.self,from:malicious)) == nil, "Reject an unrecognized storage path")
        let undo = try restarted.perform(.undoPrivate,urls:[oldFolder,current,v33,oldFile],expected:Set(fresh.entries.map(\.id)))
        try verify(undo.count == 4 && undo.issues.isEmpty && undo.state.entries.isEmpty, "Restore a mixed selection")
        try verify(try Data(contentsOf:oldFile) == sample && Data(contentsOf:inside) == sample && Data(contentsOf:v33) == sample && Data(contentsOf:current) == sample, "Original contents survive mixed restore")
        let names = try manager.contentsOfDirectory(atPath:root.path)
        try verify(!names.contains(where:{$0.hasSuffix(".noindex")}), "No duplicate or empty storage folders remain")
        return checks
    }
}
