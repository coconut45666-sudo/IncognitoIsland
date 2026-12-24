import Foundation
import CryptoKit
import Darwin

// Only a deliberate drop, file picker selection or Finder command is eligible.
// The host validates the real owner, kind, flags and location before any change.
enum SelectionFilter {
    static func accepts(_ url: URL) -> Bool {
        guard url.isFileURL, url.path.hasPrefix("/"), url.path != "/",
              !url.lastPathComponent.hasPrefix("."), !url.path.contains("\0") else {return false}
        let blocked = Set([".trash",".trashes","applications","system"])
        let reserved = [".app",".photoslibrary",".photolibrary",".appex",".framework",
                        ".xcodeproj",".bundle",".kext",".plugin",".sparsebundle",".backupbundle",".timemachine"]
        return !url.pathComponents.contains { name in
            let n = name.lowercased()
            return blocked.contains(n) || reserved.contains(where: { n.hasSuffix($0) })
        }
    }
}

enum MenuAction: String, Codable, CaseIterable {
    case privateFile, undoPrivate
    var name: String { reversal ? tr(.undo) : tr(.exclude) }
    static let service = "Incognito Island – Finder Recents…"
    var symbol: String { reversal ? "arrow.uturn.backward.circle" : "folder.badge.plus" }
    var reversal: Bool { self == .undoPrivate }
}

enum SelectionState: String, Codable {
    case normal, incognito
    var action: MenuAction { self == .incognito ? .undoPrivate : .privateFile }
    // Old files retain their restoration IDs. Any 2.0 protection has a single
    // meaning now. Never move a document just because the app was updated.
    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let s = try c.decode(String.self)
        if s == "hidden" {self = .incognito;return}
        guard let known = Self(rawValue:s) else {
            throw DecodingError.dataCorruptedError(in:c,debugDescription:"Unsupported state")
        }
        self = known
    }
}

struct MenuChoice:Equatable {
    let action:MenuAction
    let urls:[URL]
    let total:Int
    var title:String {
        let count = total > 1 ? " (\(urls.count))" : ""
        return action.name + count
    }
    static func choices(for selection:[URL], state:(URL)->SelectionState) -> [MenuChoice] {
        var groups = [MenuAction:[URL]](), seen = Set<String>()
        for url in selection where SelectionFilter.accepts(url) {
            let item = url.standardizedFileURL
            guard seen.insert(item.path).inserted else {continue}
            groups[state(item).action,default:[]].append(item)
        }
        return MenuAction.allCases.compactMap { a in
            guard let files=groups[a], !files.isEmpty else {return nil}
            return MenuChoice(action:a,urls:files,total:selection.count)
        }
    }
}

struct SelectionSnapshot {
    static let locked = ["mode":"locked"]
    var restricted:Bool {states["mode"]=="locked"}
    var states = [String:String]()
    static func identityKey(volume:Int32,inode:UInt64,born:Int,nano:Int)->String {
        MenuBridge.key("file:\(volume):\(inode):\(born):\(nano)")
    }
    mutating func set(_ state:SelectionState, path:String) {
        states[MenuBridge.key(path)]=state.rawValue
    }
    func state(of url:URL) -> SelectionState {
        let path = url.standardizedFileURL.path
        if states[MenuBridge.key(path)] == SelectionState.incognito.rawValue {return .incognito}
        var st=stat()
        if stat(path,&st)==0 {
            let k=Self.identityKey(volume:st.st_dev,inode:st.st_ino,born:st.st_birthtimespec.tv_sec,nano:st.st_birthtimespec.tv_nsec)
            if states[k] == SelectionState.incognito.rawValue {return .incognito}
        }
        return .normal
    }
}

struct MenuRequest:Codable {
    let id:UUID
    let action:MenuAction
    let created:Date
    let files:[String]
    init(_ action:MenuAction,urls:[URL]) {
        id=UUID(); self.action=action; created=Date()
        files=urls.map{ $0.standardizedFileURL.path }
    }
    var valid:Bool {
        !files.isEmpty && files.count<=500 && abs(created.timeIntervalSinceNow)<90 &&
        files.allSatisfy{$0.hasPrefix("/") && $0.utf8.count<4096 && !$0.contains("\u{0}") &&
            !$0.contains("/../") && !$0.contains("/.Trash/") && SelectionFilter.accepts(URL(fileURLWithPath:$0,isDirectory:false))}
    }
}

struct MenuBridge {
    let root:URL
    static var userHome:URL {
        if let ptr=getpwuid(getuid())?.pointee.pw_dir {return URL(fileURLWithPath:String(cString:ptr),isDirectory:true)}
        return FileManager.default.homeDirectoryForCurrentUser
    }
    static var live:MenuBridge { MenuBridge(root:userHome.appendingPathComponent("Library/Application Support/local.guilan.Recents/FinderMenuV3",isDirectory:true)) }
    private var snapshot:URL {root.appendingPathComponent("States.plist")}
    private var ready:Bool {
        var s=stat()
        return lstat(root.path,&s)==0 && (s.st_mode & S_IFMT)==S_IFDIR && s.st_uid==getuid() && s.st_mode & 0o077 == 0
    }
    func prepare() throws {
        if !ready {
            try FileManager.default.createDirectory(at:root,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
            guard ready else {throw CocoaError(.fileWriteNoPermission)}
        }
    }
    // This small record is independent of file states. The extension can show
    // the chosen language even when the file snapshot is deliberately locked.
    private var languageFile: URL {root.appendingPathComponent("Language.txt")}
    func saveLanguage(_ language: AppLanguage) throws {
        try prepare()
        if readLanguage() == language {return}
        try Data(language.rawValue.utf8).write(to: languageFile, options: .atomic)
    }
    func readLanguage() -> AppLanguage? {
        guard ready else {return nil}
        let fd = open(languageFile.path, O_RDONLY | O_CLOEXEC | O_NOFOLLOW | O_NONBLOCK)
        guard fd >= 0 else {return nil}
        defer {close(fd)}
        var info = stat()
        guard fstat(fd, &info) == 0, info.st_uid == getuid(), info.st_nlink == 1,
              (info.st_mode & S_IFMT) == S_IFREG, (1...16).contains(info.st_size) else {return nil}
        var bytes = [UInt8](repeating: 0, count: Int(info.st_size))
        let n = bytes.withUnsafeMutableBytes { read(fd, $0.baseAddress, $0.count) }
        guard n == info.st_size else {return nil}
        return AppLanguage(rawValue: String(decoding: bytes, as: UTF8.self))
    }
    // The extension can look up the current selection without receiving a list of filenames.
    static func key(_ path:String)->String {
        let normalized = path.precomposedStringWithCanonicalMapping
        return Data(SHA256.hash(data:Data(normalized.utf8))).base64EncodedString()
    }
    func readSnapshot() -> SelectionSnapshot? {
        var s=stat()
        guard ready, lstat(snapshot.path,&s)==0, (s.st_mode & S_IFMT)==S_IFREG, s.st_uid==getuid(),
              let data=try? Data(contentsOf:snapshot),
              let states=try? PropertyListDecoder().decode([String:String].self,from:data) else {return nil}
        return SelectionSnapshot(states:states)
    }
    func publish(_ value:[String:String]) throws {
        try prepare()
        if readSnapshot()?.states == value {return}
        let encoder=PropertyListEncoder();encoder.outputFormat = .binary
        try encoder.encode(value).write(to:snapshot,options:.atomic)
    }
    func post(_ request:MenuRequest) throws {
        guard ready,request.valid else {throw CocoaError(.fileWriteNoPermission)}
        let data=try PropertyListEncoder().encode(request)
        guard data.count<=8_388_608 else {throw CocoaError(.fileWriteUnknown)}
        let dest=root.appendingPathComponent(request.id.uuidString+".selection")
        try data.write(to:dest,options:.atomic)
    }
    func take() -> [MenuRequest] {
        guard ready, let files=try? FileManager.default.contentsOfDirectory(at:root,includingPropertiesForKeys:nil) else{return []}
        var requests = [MenuRequest]()
        for file in files where file.pathExtension == "selection" {
            guard let id=UUID(uuidString:file.deletingPathExtension().lastPathComponent) else {continue}
            var s=stat()
            guard lstat(file.path,&s)==0, (s.st_mode & S_IFMT)==S_IFREG, s.st_uid==getuid(), s.st_nlink==1,s.st_size<=8_388_608,
                  let data=try? Data(contentsOf:file),
                  let req=try? PropertyListDecoder().decode(MenuRequest.self,from:data), id == req.id else {continue}
            guard unlink(file.path)==0 else{continue}
            if req.valid {requests.append(req)}
        }
        return requests.sorted{$0.created<$1.created}
    }
}
