import Foundation
import Darwin

struct UserIssue:LocalizedError {
    let text:String
    init(_ value:String) {text=value}
    var errorDescription:String? {text}
    static func system(_ message:TextKey,_ code:Int32 = errno)->UserIssue {
        UserIssue(tr(message)+" ("+String(cString:strerror(code))+")")
    }
}

struct FileStamp:Codable,Equatable {
    let dev:Int32
    let inode:UInt64
    let seconds:Int
    let nanos:Int
    init(_ s:stat) {
        dev=s.st_dev; inode=s.st_ino
        seconds=s.st_birthtimespec.tv_sec; nanos=s.st_birthtimespec.tv_nsec
    }
    var key:String {SelectionSnapshot.identityKey(volume:dev,inode:inode,born:seconds,nano:nanos)}
}

// Storage names are deliberately independent of the user's interface language.
// A missing storage key is the exact on-disk format used through 3.2.
// The enum restricts decoded paths to the known, single-component names.
enum StorageFolder: String, Codable {
    case standard = "IncognitoIsland.noindex"
    case version33 = "GuiLan.noindex"
    case legacy = "归览保护.noindex"
}

struct Entry:Codable,Identifiable {
    let id:UUID
    let kind:SelectionState
    let original:String
    let file:FileStamp
    let container:FileStamp
    let created:Date
    var directory:Bool? = nil
    var storage:StorageFolder? = nil
    var location:StorageFolder {storage ?? .legacy}
    var isFolder:Bool { directory == true }
    var source:URL { URL(fileURLWithPath:original,isDirectory:isFolder) }
    var protected:URL { source.deletingLastPathComponent().appendingPathComponent(location.rawValue,isDirectory:true).appendingPathComponent(source.lastPathComponent,isDirectory:isFolder) }
    var valid:Bool {
        kind == .incognito && original.hasPrefix("/") && !original.contains("\0") &&
        !original.contains("/../") && source.standardizedFileURL.path == original && !source.lastPathComponent.hasPrefix(".")
    }
}

private func fdMatches(_ fd:Int32, _ tag:String, _ value:String)->Bool {
    let bytes=Array(value.utf8)
    var actual=[UInt8](repeating:0,count:bytes.count)
    return fgetxattr(fd,tag,&actual,actual.count,0,0) == bytes.count && actual == bytes
}
private func createTag(_ fd:Int32,_ tag:String,_ value:String)throws {
    let data=Array(value.utf8)
    let code=data.withUnsafeBytes {fsetxattr(fd,tag,$0.baseAddress,$0.count,0,XATTR_CREATE)}
    guard code==0,fdMatches(fd,tag,value) else {throw UserIssue.system(.tagFailure)}
}

// Keep both parent directories open. All moving and unlinking is relative to
// these directory descriptors. Only our own link, never a document, is unlinked.
final class NativePair {
    static let directory=StorageFolder.standard.rawValue
    private var storage:StorageFolder
    private var component:String {storage.rawValue}
    static let groupTag="local.guilan.native-container"
    static let groupValue="v2"
    static let linkTag="local.guilan.native-link"
    let original:URL
    let name:String
    let parent:Int32
    private(set) var folder:Int32 = -1
    private(set) var folderID:FileStamp?
    private var relative:String {component+"/"+name}
    private static func checked(_ fd:Int32,_ name:String)throws -> stat? {
        var s=stat()
        if fstatat(fd,name,&s,AT_SYMLINK_NOFOLLOW)==0 {return s}
        if errno == ENOENT {return nil}
        throw UserIssue.system(.verifyPath)
    }
    static func identity(_ fd:Int32)throws->FileStamp {
        var s=stat()
        guard fstat(fd,&s)==0 else {throw UserIssue.system(.verifyIdentity)}
        return FileStamp(s)
    }
    static func allowedPath(_ url:URL) -> Bool {
        let u=url.standardizedFileURL
        guard SelectionFilter.accepts(u), u.pathComponents.count >= 3 else { return false }
        let home=MenuBridge.userHome.standardizedFileURL.path
        let forbidden=Set(["/Users","/Users/Shared","/System","/Applications","/Library","/Volumes",
                           "/private","/private/var","/private/tmp","/usr","/opt","/bin","/sbin","/etc","/dev",
                           "/var","/tmp","/cores","/Network",home] +
            ["Desktop","Documents","Downloads","Library","Applications","Music","Movies","Pictures",
             "Public","Sites","Shared","Developer"].map {home+"/"+$0})
        let p=u.path
        let iCloud = home+"/Library/Mobile Documents/com~apple~CloudDocs/"
        let provider = home+"/Library/CloudStorage/"
        let selectedCloudChild = (p.hasPrefix(iCloud) && !["Desktop","Documents","Downloads"].contains(String(p.dropFirst(iCloud.count)))) ||
            (p.hasPrefix(provider) && p.dropFirst(provider.count).contains("/"))
        if forbidden.contains(p) || home.hasPrefix(p+"/") || Bundle.main.bundleURL.path.hasPrefix(p+"/") ||
            (p.hasPrefix(home+"/Library/") && !selectedCloudChild) || p.hasPrefix("/Library/") || p.hasPrefix("/System/") ||
            (["Users","Volumes"].contains(u.pathComponents[1]) && u.pathComponents.count<=3) {return false}
        return !u.pathComponents.contains { $0.lowercased().hasSuffix(".noindex") }
    }
    init(_ url:URL,storage:StorageFolder = .standard)throws {
        self.storage=storage
        let path=url.standardizedFileURL
        guard path.isFileURL, !path.lastPathComponent.isEmpty,
              !path.lastPathComponent.contains("/"), !path.path.contains("\0") else {throw UserIssue(tr(.regular))}
        original=path; name=path.lastPathComponent
        parent=open(path.deletingLastPathComponent().path,O_RDONLY|O_CLOEXEC|O_DIRECTORY|O_NOFOLLOW)
        guard parent>=0 else {throw UserIssue.system(.noAccess)}
    }
    deinit {if folder>=0 {close(folder)}; close(parent)}
    private func openFolder(create:Bool)throws {
        var created=false
        if create && mkdirat(parent,component,0o700)==0 {created=true}
        else if create && errno != EEXIST {throw UserIssue.system(.createFolder)}
        folder=openat(parent,component,O_DIRECTORY|O_NOFOLLOW|O_CLOEXEC|O_RDONLY)
        guard folder>=0 else {throw UserIssue.system(.openFolder)}
        var s=stat()
        guard fstat(folder,&s)==0, s.st_uid==getuid(),(s.st_mode & S_IFMT)==S_IFDIR else {throw UserIssue(tr(.ownerMismatch))}
        folderID=FileStamp(s)
        if created {
            do {try createTag(folder,Self.groupTag,Self.groupValue)}
            catch {
                if let info=try? Self.checked(parent,component), FileStamp(info)==folderID {
                    _=unlinkat(parent,component,AT_REMOVEDIR)
                }
                throw error
            }
        }
        guard fdMatches(folder,Self.groupTag,Self.groupValue), (s.st_mode & 0o022)==0 else {
            throw UserIssue(tr(.unsafeFolder))
        }
    }
    private func folderMatches()->Bool {
        guard folder>=0, let info=try? Self.checked(parent,component),
              (info.st_mode & S_IFMT)==S_IFDIR, info.st_uid==getuid(), FileStamp(info)==folderID else {return false}
        return fdMatches(folder,Self.groupTag,Self.groupValue)
    }
    func removeFolderIfEmpty() {
        // AT_REMOVEDIR never recurses. Even a single foreign item prevents removal.
        if folderMatches() {_ = unlinkat(parent,component,AT_REMOVEDIR)}
    }
    static func matches(_ s:stat, _ record:Entry)->Bool {
        let safeKind = record.isFolder ? (s.st_mode & S_IFMT)==S_IFDIR :
            ((s.st_mode & S_IFMT)==S_IFREG && s.st_nlink==1)
        return safeKind && s.st_uid==getuid() && FileStamp(s)==record.file
    }
    private func documentMatches(_ dir:Int32,_ record:Entry)->Bool {
        guard let s=try? Self.checked(dir,name) else {return false}
        return Self.matches(s,record)
    }
    func checkedURL(_ record:Entry)throws -> URL {
        storage=record.location
        try openFolder(create:false)
        guard record.valid,record.original==original.path,folderMatches(),record.container==folderID,
              documentMatches(folder,record) else {throw UserIssue(tr(.originalMissing))}
        return record.protected
    }
    private func destination(_ dir:Int32)->String? {
        var buffer=[UInt8](repeating:0,count:Int(PATH_MAX))
        let n=readlinkat(dir,name,&buffer,buffer.count)
        guard n>0, n<buffer.count else {return nil}
        return String(bytes:buffer.prefix(n),encoding:.utf8)
    }
    private func managedLink(_ dir:Int32,_ record:Entry)->Bool {
        guard let info=try? Self.checked(dir,name), (info.st_mode & S_IFMT)==S_IFLNK,
              info.st_uid==getuid(),info.st_nlink==1,destination(dir)==relative else {return false}
        let fd=openat(dir,name,O_RDONLY|O_SYMLINK|O_CLOEXEC)
        guard fd>=0 else {return false}
        defer {close(fd)}
        return (try? Self.identity(fd))==FileStamp(info) && fdMatches(fd,Self.linkTag,record.id.uuidString)
    }
    private func removeOurLink(_ dir:Int32,_ record:Entry)throws {
        guard managedLink(dir,record),unlinkat(dir,name,0)==0 else {
            throw UserIssue(tr(.unverifiedLink))
        }
    }
    private func prepareLink(_ record:Entry)throws {
        guard symlinkat(relative,folder,name)==0 else {throw UserIssue.system(.linkConflict)}
        let fd=openat(folder,name,O_RDONLY|O_SYMLINK|O_CLOEXEC)
        guard fd>=0 else {throw UserIssue.system(.newLinkInvalid)}
        defer {close(fd)}
        let identity=try Self.identity(fd)
        do {
            try createTag(fd,Self.linkTag,record.id.uuidString)
            guard managedLink(folder,record) else {throw UserIssue(tr(.linkUnsupported))}
        } catch {
            if let info=try? Self.checked(folder,name), (info.st_mode & S_IFMT)==S_IFLNK,
               identity==FileStamp(info),destination(folder)==relative {_=unlinkat(folder,name,0)}
            throw error
        }
    }
    func plan(_ kind:SelectionState)throws -> Entry {
        guard Self.allowedPath(original), kind == .incognito else {
            throw UserIssue(tr(.invalidTarget))
        }
        guard let s=try Self.checked(parent,name),s.st_uid==getuid(),
              s.st_flags & UInt32(UF_IMMUTABLE|SF_IMMUTABLE|UF_APPEND|SF_APPEND)==0 else {
            throw UserIssue(tr(.ownerOnly))
        }
        let isFolder=(s.st_mode & S_IFMT)==S_IFDIR
        guard isFolder || ((s.st_mode & S_IFMT)==S_IFREG && s.st_nlink==1) else {
            throw UserIssue(tr(.special))
        }
        guard Self.allowedPath(original.resolvingSymlinksInPath()) else {
            throw UserIssue(tr(.invalidLocation))
        }
        if isFolder {
            let traits = try original.resourceValues(forKeys:[.isPackageKey,.isVolumeKey])
            guard traits.isPackage != true, traits.isVolume != true else {
                throw UserIssue(tr(.noPackage))
            }
        }
        if (try? original.resourceValues(forKeys:[.isAliasFileKey]).isAliasFile)==true {throw UserIssue(tr(.noAlias))}
        try openFolder(create:true)
        guard let folderID,folderID.dev==s.st_dev,try Self.checked(folder,name)==nil else {
            throw UserIssue(tr(.collision))
        }
        return Entry(id:UUID(),kind:kind,original:original.path,file:FileStamp(s),container:folderID,created:Date(),directory:isFolder ? true : nil,storage:storage == .legacy ? nil : storage)
    }
    // The journal must already be durable. One operation swaps a file and its
    // final relative symlink. There is no moment when the old name is missing.
    func apply(_ record:Entry)throws {
        guard record.valid,record.location==storage,record.original==original.path,folderMatches(),record.container==folderID,documentMatches(parent,record) else {
            throw UserIssue(tr(.changed))
        }
        try prepareLink(record)
        guard documentMatches(parent,record),managedLink(folder,record),folderMatches() else {
            if managedLink(folder,record) {try removeOurLink(folder,record)}
            throw UserIssue(tr(.swapChanged))
        }
        guard renameatx_np(parent,name,folder,name,UInt32(RENAME_SWAP))==0 else {
            let saved=errno
            try removeOurLink(folder,record)
            throw UserIssue.system(.swapFailed,saved)
        }
        guard documentMatches(folder,record),managedLink(parent,record),folderMatches() else {
            throw UserIssue(tr(.verifySwap))
        }
    }
    func neverMoved(_ record:Entry)->Bool {
        documentMatches(parent,record) && !managedLink(folder,record)
    }
    func restore(_ record:Entry)throws {
        storage=record.location
        guard record.valid,record.original==original.path else {throw UserIssue(tr(.pathMismatch))}
        // A journal may survive a crash immediately before the exchange or after undo.
        if documentMatches(parent,record) {
            if (try? openFolder(create:false)) != nil, folderMatches(), record.container==folderID {
                if managedLink(folder,record) {try removeOurLink(folder,record)}
                removeFolderIfEmpty()
            }
            return
        }
        try openFolder(create:false)
        guard folderMatches(),record.container==folderID,documentMatches(folder,record) else {
            throw UserIssue(tr(.missingSafe))
        }
        if try Self.checked(parent,name)==nil {
            guard renameatx_np(folder,name,parent,name,UInt32(RENAME_EXCL))==0 else {
                throw UserIssue.system(.cannotWrite)
            }
        } else {
            guard managedLink(parent,record) else {throw UserIssue(tr(.occupied))}
            guard renameatx_np(parent,name,folder,name,UInt32(RENAME_SWAP))==0 else {throw UserIssue.system(.restoreFailed)}
            guard documentMatches(parent,record) else {throw UserIssue(tr(.checkRestored))}
            try removeOurLink(folder,record)
        }
        guard documentMatches(parent,record) else {throw UserIssue(tr(.restoreMismatch))}
        removeFolderIfEmpty()
    }
}
