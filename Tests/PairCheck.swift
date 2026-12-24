import Foundation
import Darwin
import ImageIO
@main struct PairCheck {
 static func main() throws {
    let fm=FileManager.default
    let root=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("GLNative-"+UUID().uuidString,isDirectory:true)
    try fm.createDirectory(at:root,withIntermediateDirectories:true)
    defer {try? fm.removeItem(at:root)}
    var count=0
    func ok(_ value:Bool,_ text:String)throws {
        guard value else {throw UserIssue("FAIL "+text)}
        count+=1;print("OK",text)
    }
    let data=Data(base64Encoded:"iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=")!
    func use(_ f:URL)throws {
        var ts=timespec()
        clock_gettime(CLOCK_REALTIME,&ts)
        guard setxattr(f.path,"com.apple.lastuseddate#PS",&ts,MemoryLayout<timespec>.size,0,0)==0 else {throw UserIssue("Could not create a test fixture")}
    }
    func fileDate(_ path:String)->Date? {
        var ts=timespec()
        guard getxattr(path,"com.apple.lastuseddate#PS",&ts,MemoryLayout<timespec>.size,0,0)>0 else {return nil}
        return Date(timeIntervalSince1970:TimeInterval(ts.tv_sec))
    }
    func sample(_ path:String,used:Bool=false)throws->URL {
        let file=root.appendingPathComponent(path)
        try fm.createDirectory(at:file.deletingLastPathComponent(),withIntermediateDirectories:true)
        try data.write(to:file)
        if used {try use(file)}
        return file
    }
    func meta(_ u:URL,follow:Bool=false)->stat? {
        var s=stat()
        return (follow ? stat(u.path,&s) : lstat(u.path,&s))==0 ? s:nil
    }
    func isRegular(_ u:URL)->Bool {meta(u).map{($0.st_mode & S_IFMT)==S_IFREG} ?? false}
    func isLink(_ u:URL)->Bool {meta(u).map{($0.st_mode & S_IFMT)==S_IFLNK} ?? false}
    let base=root.appendingPathComponent("App",isDirectory:true)
    let engine=NativeEngine(base:base)
    let a=try sample("目录/海面.png",used:true)
    let b=try sample("目录/云朵.jpg")
    let c=try sample("另一个目录/海面.png",used:true)
    let pos=FileStamp(meta(a)!)
    let recorded=fileDate(a.path)
    let choices=try engine.choices([a,b,c])
    try ok(choices.map(\.action)==[.privateFile] && choices[0].urls==[a,b,c],"Recently used and unopened files share the same exclusion action")
    let start=try engine.perform(.privateFile,urls:[a,c])
    if !start.issues.isEmpty {throw UserIssue(start.issues.joined(separator:" ")) }
    let one=start.state.match(a)!
    try ok(start.count==2 && isLink(a) && isLink(c),"Identical names in separate directories each get their own link")
    try ok(try fm.destinationOfSymbolicLink(atPath:a.path)==NativePair.directory+"/"+a.lastPathComponent,"Links use relative paths")
    try ok(isRegular(one.protected) && FileStamp(meta(one.protected)!)==pos,"A sibling non-indexed folder preserves the original identity")
    try ok(try Data(contentsOf:a)==data && FileStamp(meta(a,follow:true)!)==pos,"Reads at the old path reach the same original")
    try ok(CGImageSourceCreateWithURL(a as CFURL,nil) != nil,"ImageIO can decode the original through the link")
    try ok(fileDate(one.protected.path)==recorded,"The original last-used attribute stays intact")
    try ok(getxattr(one.protected.path,NativePair.linkTag,nil,0,0,0)<0,"No Incognito Island metadata is attached to the original")
    try ok(try engine.choices([a,one.protected]).map(\.action)==[.undoPrivate],"Both the link and its target offer only the restore action")
    let pre=try engine.perform(.privateFile,urls:[b])
    try ok(pre.count==1 && pre.state.match(b)?.kind == .incognito && isLink(b),"Exclusion works before first open")
    try use(b)
    let reboot=NativeEngine(base:base)
    try ok(try reboot.choices([b]).map(\.action)==[.undoPrivate],"A file opened at its original path can still be restored after restart")
    let reverse=try reboot.perform(.undoPrivate,urls:[a,b.deletingLastPathComponent().appendingPathComponent("不在列表里.png")])
    try ok(reverse.count==1 && reverse.issues.count==1 && isRegular(a) && isLink(b),"Restore only matching records in the selection")
    try ok(try Data(contentsOf:a)==data && FileStamp(meta(a)!)==pos && meta(one.protected)==nil,"Restore preserves the name, contents and identity and removes the link")
    let restored=try reboot.perform(.undoPrivate,urls:[pre.state.match(b)!.protected])
    try ok(restored.count==1 && isRegular(b) && fileDate(b.path) != nil,"Restore from the non-indexed location preserves the last-used date")
    try ok(meta(one.protected.deletingLastPathComponent())==nil,"Only the empty managed directory is removed after the last restore")
    try fm.removeItem(at:c)
    try ok(try reboot.perform(.undoPrivate,urls:[c]).count==1 && isRegular(c),"A missing link can be restored without replacing anything")
    let d=try sample("占位/原件.png",used:true)
    let collision=try engine.perform(.privateFile,urls:[d]).state.match(d)!
    try fm.removeItem(at:d)
    let other=Data("另一个文件".utf8);try other.write(to:d)
    let blocked=try engine.perform(.undoPrivate,urls:[d])
    try ok(blocked.count==0 && !blocked.issues.isEmpty && (try Data(contentsOf:d))==other && (try Data(contentsOf:collision.protected))==data,"An occupied original path preserves both files")
    try fm.removeItem(at:d)
    try fm.createSymbolicLink(at:d,withDestinationURL:a)
    try ok(try engine.perform(.undoPrivate,urls:[d]).count==0 && isLink(d) && Data(contentsOf:d)==data,"An unrelated link survives")
    try fm.removeItem(at:d)
    _=try engine.perform(.undoPrivate,urls:[d])
    let e=try sample("未管理的目录/图片.png")
    let group=e.deletingLastPathComponent().appendingPathComponent(NativePair.directory,isDirectory:true)
    try fm.createDirectory(at:group,withIntermediateDirectories:false)
    try ok(try engine.perform(.privateFile,urls:[e]).count==0 && isRegular(e),"Refuse an unmanaged directory with the same name")
    try fm.removeItem(at:group)
    try fm.createSymbolicLink(at:group,withDestinationURL:root)
    try ok(try engine.perform(.privateFile,urls:[e]).count==0 && isRegular(e),"Refuse a link in place of the managed directory")
    let f=try sample("另建链接/文件.png")
    let hard=f.deletingLastPathComponent().appendingPathComponent("同一原件.png")
    try fm.linkItem(at:f,to:hard)
    try ok(try engine.perform(.privateFile,urls:[hard]).count==0 && isRegular(f),"Do not move a hard link")
    let g=try sample("中断/样本.png")
    let pair=try NativePair(g)
    let pending=try pair.plan(.incognito)
    var book=try engine.store.load()
    book.entries.append(pending); try engine.store.save(book)
    try ok(try reboot.perform(.undoPrivate,urls:[g]).count==1 && isRegular(g),"Recover an interruption after journaling and before exchange")
    let h=try sample("第二次中断/样本.png")
    let entry=try engine.perform(.privateFile,urls:[h]).state.match(h)!
    try NativePair(h).restore(entry)
    try ok(try reboot.perform(.undoPrivate,urls:[h]).count==1 && isRegular(h),"Retry a restore interrupted before journal cleanup")
    let i=try sample("恶意替换/图片.png")
    let old=try engine.perform(.privateFile,urls:[i]).state.match(i)!
    try other.write(to:old.protected,options:.atomic)
    let changed=try engine.perform(.undoPrivate,urls:[i])
    try ok(changed.count==0 && (try Data(contentsOf:i))==other && changed.state.entries.count==1,"Reject a replaced target and keep its record and contents")
    try ok(meta(engine.store.url)!.st_mode & 0o077 == 0,"Only the owner can read the restore journal")
    let j=try sample("App.app/测试.docx")
    try ok(try engine.perform(.privateFile,urls:[j]).count==0 && isRegular(j),"Do not move items from app bundles")
    let parent=root.appendingPathComponent("包含 子目录 的项目",isDirectory:true)
    let inside=try sample("包含 子目录 的项目/一/二/合同.docx")
    let leaf=try sample("包含 子目录 的项目/照片.png")
    let before=FileStamp(meta(parent)!)
    let originalLeaf=FileStamp(meta(inside)!)
    let batch=try engine.perform(.privateFile,urls:[inside,leaf,parent,parent])
    if !batch.issues.isEmpty {throw UserIssue(batch.issues.joined(separator:" ")) }
    let folder=batch.state.match(parent)!
    try ok(batch.count==1 && isLink(parent) && folder.isFolder && FileStamp(meta(folder.protected)!)==before,"A drop containing a parent and child exchanges only the parent")
    try ok(try Data(contentsOf:inside)==data && FileStamp(meta(inside)!)==originalLeaf,"Nested items retain their identities and original paths")
    try ok(try NativePair(folder.source).checkedURL(folder)==folder.protected,"An entire folder can be validated for opening")
    let extra=parent.appendingPathComponent("后来加入的.txt")
    try other.write(to:extra)
    try ok(try Data(contentsOf:folder.protected.appendingPathComponent(extra.lastPathComponent))==other,"Files added through the old path join the non-indexed folder")
    try ok(try engine.perform(.privateFile,urls:[extra]).count==0 && isRegular(extra),"Do not add a second exclusion for a child of an excluded folder")
    try ok(try engine.choices([parent]).map(\.action)==[.undoPrivate],"A folder link offers the restore command")
    let undone=try reboot.perform(.undoPrivate,urls:[folder.source])
    try ok(undone.count==1 && !isLink(parent) && FileStamp(meta(parent)!)==before && meta(folder.protected)==nil,"Dragging out restores the same directory in place")
    try ok(try Data(contentsOf:extra)==other && FileStamp(meta(inside)!)==originalLeaf,"Folder restore preserves new files and nested contents")
    let preChild=try reboot.perform(.privateFile,urls:[leaf])
    let child=preChild.state.match(leaf)!
    let nested=try reboot.perform(.privateFile,urls:[parent])
    try ok(nested.count==1 && isLink(leaf) && !nested.state.topLevel.contains(where:{$0.id==child.id}),"Existing child records remain independent under a newly excluded folder")
    try ok(try reboot.perform(.undoPrivate,urls:[leaf]).count==0 && isLink(leaf),"A child exclusion cannot be changed while its parent is excluded")
    let outside=try reboot.perform(.undoPrivate,urls:[parent])
    try ok(outside.count==1 && outside.state.topLevel.contains(where:{$0.id==child.id}) && isLink(leaf),"Restoring the parent reveals the child records again")
    try ok(try reboot.perform(.undoPrivate,urls:[leaf]).count==1 && isRegular(leaf),"Independent children remain restorable")
    let incoming=URL(fileURLWithPath:parent.path,isDirectory:false)
    let folderAgain=try reboot.perform(.privateFile,urls:[incoming])
    try ok(folderAgain.count==1 && folderAgain.state.match(parent)?.isFolder==true,"Recognize directories even without a trailing slash")
    try fm.removeItem(at:parent)
    try fm.createDirectory(at:parent,withIntermediateDirectories:false)
    let refusal=try engine.perform(.undoPrivate,urls:[parent])
    try ok(refusal.count==0 && !refusal.issues.isEmpty && meta(folder.protected) != nil,"Keep both directories if a name collision prevents restore")
    try fm.removeItem(at:parent)
    try ok(try engine.perform(.undoPrivate,urls:[parent]).count==1 && meta(inside) != nil,"Retry a folder restore once the old location is available")
    let txt=try sample("文件/新建.txt")
    try ok(try engine.perform(.privateFile,urls:[txt]).count==1 && isLink(txt),"Accept a user-selected regular file")
    try ok(try engine.perform(.undoPrivate,urls:[txt]).count==1 && isRegular(txt),"Restore a regular file completely")
    try ok(!NativePair.allowedPath(MenuBridge.userHome) && !NativePair.allowedPath(MenuBridge.userHome.appendingPathComponent("Desktop")) && !NativePair.allowedPath(URL(fileURLWithPath:"/Volumes/Disk1")),"Reject the home directory, Desktop and volume roots")
    try ok(try engine.perform(.privateFile,urls:[base,root]).count==0 && !isLink(root) && !isLink(base),"Refuse Incognito Island state files and their ancestors")
    let raw=try Data(contentsOf:engine.store.url)
    try fm.removeItem(at:engine.store.url)
    try fm.createSymbolicLink(at:engine.store.url,withDestinationURL:j)
    var rejected=false
    do {_=try engine.perform(.privateFile,urls:[a])}catch {rejected=true}
    try ok(rejected && (try Data(contentsOf:j))==data && isRegular(a),"Do not follow a replacement journal link")
    try fm.removeItem(at:engine.store.url)
    try raw.write(to:engine.store.url)
    try ok(try engine.store.load().entries.count==1,"The journal can be loaded again")
    print("Passed",count)
    print("Passed",try Compatibility.run())
 }
}
