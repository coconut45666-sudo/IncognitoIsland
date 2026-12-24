import Foundation
import Darwin

struct Rules:Codable {
    let version:Int
    var entries:[Entry]
    static let empty=Rules(version:2,entries:[])
    // A parent can be added after one of its children. Existing child
    // records stay independent, so undoing the parent never exposes them.
    func ancestor(of url:URL) -> Entry? {
        let p = url.standardizedFileURL.path
        return entries.first { $0.isFolder && (p.hasPrefix($0.original+"/") || p.hasPrefix($0.protected.path+"/")) }
    }
    var topLevel:[Entry] {
        let dirs=Set(entries.filter(\.isFolder).map(\.original))
        guard !dirs.isEmpty else {return entries}
        return entries.filter { item in
            var p=item.source.deletingLastPathComponent()
            while p.path.count>1 {
                if dirs.contains(p.path) {return false}
                p=p.deletingLastPathComponent()
            }
            return true
        }
    }
    var snapshot: SelectionSnapshot {
        var s=SelectionSnapshot()
        for item in entries {
            s.set(item.kind,path:item.original)
            s.set(item.kind,path:item.protected.path)
            s.states[item.file.key]=item.kind.rawValue
        }
        return s
    }
    func match(_ url:URL)->Entry? {
        let path=url.standardizedFileURL.path
        if let hit=entries.first(where:{ $0.original==path || $0.protected.path==path }) {return hit}
        var info=stat()
        guard stat(path,&info)==0 else {return nil}
        let key=FileStamp(info)
        return entries.first{$0.file==key}
    }
}

struct RuleStore {
    static let baseURL=FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/local.guilan.Recents",isDirectory:true)
    let base:URL
    var url:URL {base.appendingPathComponent("NativeRules.plist")}
    var bridge:MenuBridge {MenuBridge(root:base.appendingPathComponent("FinderMenuV3",isDirectory:true))}
    func prepare()throws {
        var s=stat()
        if lstat(base.path,&s) != 0,errno==ENOENT {
            try FileManager.default.createDirectory(at:base,withIntermediateDirectories:true,attributes:[.posixPermissions:0o700])
        }
        guard lstat(base.path,&s)==0,s.st_uid==getuid(),(s.st_mode & S_IFMT)==S_IFDIR,s.st_mode & 0o077==0 else {
            throw UserIssue(tr(.stateUnavailable))
        }
    }
    func load()throws -> Rules {
        try prepare()
        let fd=open(url.path,O_RDONLY|O_NOFOLLOW|O_NONBLOCK|O_CLOEXEC)
        if fd<0 && errno==ENOENT {return .empty}
        guard fd>=0 else {throw UserIssue(tr(.journalRead))}
        let f=FileHandle(fileDescriptor:fd,closeOnDealloc:true)
        defer {try? f.close()}
        var s=stat()
        guard fstat(fd,&s)==0, s.st_uid==getuid(),s.st_nlink==1,(s.st_mode & S_IFMT)==S_IFREG,
              s.st_size>0,s.st_size<16_777_216,let data=try f.readToEnd(),
              let book=try? PropertyListDecoder().decode(Rules.self,from:data),
              book.version==2,book.entries.allSatisfy({$0.valid}),
              Set(book.entries.map(\.original)).count==book.entries.count,
              Set(book.entries.map(\.id)).count==book.entries.count else {
            throw UserIssue(tr(.journalInvalid))
        }
        return book
    }
    func save(_ book:Rules)throws {
        try prepare()
        var s=stat()
        let result=lstat(url.path,&s)
        if result==0 {
            guard s.st_uid==getuid(),(s.st_mode & S_IFMT)==S_IFREG,s.st_nlink==1 else {throw UserIssue(tr(.journalLocation))}
        } else if errno != ENOENT {throw UserIssue(tr(.journalCheck))}
        let encoder=PropertyListEncoder();encoder.outputFormat = .binary
        let data=try encoder.encode(book)
        guard data.count<16_777_216 else {throw UserIssue(tr(.journalFull))}
        let dir=open(base.path,O_DIRECTORY|O_RDONLY|O_NOFOLLOW|O_CLOEXEC)
        guard dir>=0 else {throw UserIssue(tr(.journalDir))}
        defer {close(dir)}
        let temp="."+UUID().uuidString+".native"
        let fd=openat(dir,temp,O_WRONLY|O_CREAT|O_EXCL|O_NOFOLLOW|O_CLOEXEC,0o600)
        guard fd>=0 else {throw UserIssue(tr(.journalCreate))}
        defer {close(fd);_ = unlinkat(dir,temp,0)}
        try data.withUnsafeBytes {bytes in
            var offset=0
            while offset<bytes.count {
                let n=write(fd,bytes.baseAddress!.advanced(by:offset),bytes.count-offset)
                if n<0 && errno==EINTR {continue}
                guard n>0 else {throw UserIssue.system(.journalSave)}
                offset+=n
            }
        }
        guard fsync(fd)==0,renameat(dir,temp,dir,url.lastPathComponent)==0 else {throw UserIssue.system(.journalWrite)}
        _=fsync(dir)
    }
    // One journal writer per user. Multiple callbacks in the app also run
    // on the same serial dispatch queue.
    func serialized<T>(_ body:()throws->T)throws->T {
        try prepare()
        let lock=base.appendingPathComponent(".native-lock")
        let fd=open(lock.path,O_RDWR|O_NOFOLLOW|O_CLOEXEC|O_CREAT|O_NONBLOCK,0o600)
        guard fd>=0 else {throw UserIssue(tr(.journalLock))}
        defer {close(fd)}
        var s=stat()
        guard fstat(fd,&s)==0,s.st_uid==getuid(),(s.st_mode & S_IFMT)==S_IFREG,s.st_nlink==1,flock(fd,LOCK_EX|LOCK_NB)==0 else {
            throw UserIssue(tr(.alreadyBusy))
        }
        defer {_ = flock(fd,LOCK_UN)}
        return try body()
    }
}

final class NativeEngine {
    struct Change {
        var count=0
        var issues=[String]()
        var state=Rules.empty
    }
    let store:RuleStore
    init(base:URL=RuleStore.baseURL) {store=RuleStore(base:base)}
    func refresh()throws -> Rules {
        let book=try store.load()
        try store.bridge.publish(book.snapshot.states)
        return book
    }
    func choices(_ urls:[URL])throws -> [MenuChoice] {
        let s=try store.load().snapshot
        return MenuChoice.choices(for:urls) {u in s.state(of:u)}
    }
    func perform(_ action:MenuAction,urls:[URL],expected:Set<UUID>?=nil,publish:Bool=true)throws -> Change {
        guard !urls.isEmpty,urls.count<=500 else {throw UserIssue(tr(.limit))}
        return try store.serialized {
            var report=Change()
            var seen=Set<String>()
            // Parents precede their descendants even when Finder delivers a
            // mixed selection. Never traverse the contents of a dropped folder.
            let ordered=urls.sorted { $0.pathComponents.count<$1.pathComponents.count }
            var handledDirectories=[String]()
            for choice in ordered where seen.insert(choice.standardizedFileURL.path).inserted {
                if handledDirectories.contains(where:{choice.standardizedFileURL.path.hasPrefix($0+"/")}) {continue}
                do {
                    let url=choice.standardizedFileURL
                    let actual = url.resolvingSymlinksInPath().path
                    let base = store.base.resolvingSymlinksInPath().path
                    guard url.isFileURL, !url.path.hasPrefix(store.base.path+"/"),url.path != store.base.path,
                          !actual.hasPrefix(base+"/"), !base.hasPrefix(actual+"/"), actual != base else {
                        throw UserIssue(tr(.ownData))
                    }
                    var book=try store.load()
                    if action.reversal {
                        guard let item=book.match(url), item.kind.action==action,(expected?.contains(item.id) ?? true) else {throw UserIssue(tr(.stateChanged))}
                        guard book.ancestor(of:item.source)==nil else {throw UserIssue(tr(.restoreParent))}
                        try NativePair(item.source).restore(item)
                        book.entries.removeAll{$0.id==item.id}
                        try store.save(book)
                    } else {
                        guard book.match(url)==nil,book.ancestor(of:url)==nil else {
                            throw UserIssue(tr(.alreadyExcluded))
                        }
                        let pair=try NativePair(url)
                        let entry:Entry
                        do {entry=try pair.plan(.incognito)}
                        catch {pair.removeFolderIfEmpty();throw error}
                        // Recovery data reaches stable storage before the filename exchange.
                        book.entries.append(entry)
                        do {try store.save(book)} catch {pair.removeFolderIfEmpty();throw error}
                        do {
                            try pair.apply(entry)
                            if entry.isFolder {handledDirectories.append(entry.original)}
                        }
                        catch {
                            if pair.neverMoved(entry) {
                                book.entries.removeAll{$0.id==entry.id}
                                try store.save(book)
                                pair.removeFolderIfEmpty()
                            }
                            throw error
                        }
                    }
                    report.count+=1
                } catch {report.issues.append(choice.lastPathComponent+" · "+error.localizedDescription)}
            }
            report.state=try store.load()
            do {if publish {try store.bridge.publish(report.state.snapshot.states)}}
            catch {report.issues.append(tr(.finderRefresh))}
            return report
        }
    }
}

extension MenuBridge {
    func watch(on queue:DispatchQueue,notify:@escaping ()->Void)throws->DispatchSourceFileSystemObject {
        let fd=open(root.path,O_EVTONLY|O_DIRECTORY|O_CLOEXEC|O_NOFOLLOW)
        guard fd>=0 else {throw UserIssue(tr(.finderReceive))}
        let source=DispatchSource.makeFileSystemObjectSource(fileDescriptor:fd,eventMask:[.write],queue:queue)
        source.setCancelHandler { _=close(fd) };source.setEventHandler(handler:notify);source.resume()
        return source
    }
}
