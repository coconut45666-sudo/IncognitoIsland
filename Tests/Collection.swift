import Foundation
import Darwin

// A collection-sized round trip with collision-prone names. Nothing under the
// current user's Documents, Desktop, Application Support or Downloads is read.
@main struct CollectionCheck {
    static func main()throws {
        let fm=FileManager.default
        let root=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString,isDirectory:true)
        try fm.createDirectory(at:root,withIntermediateDirectories:false)
        defer {try? fm.removeItem(at:root)}
        let engine=NativeEngine(base:root.appendingPathComponent("Rules",isDirectory:true))
        var samples:[(URL,FileStamp,Data)]=[]
        var checks=0
        func verify(_ flag:Bool,_ desc:String)throws {
            guard flag else {throw UserIssue("FAIL "+desc)}
            checks+=1;print("OK",desc)
        }
        for i in 0..<61 {
            let parent=root.appendingPathComponent("试验材料-\(i/8)",isDirectory:true)
            try fm.createDirectory(at:parent,withIntermediateDirectories:true)
            let file=parent.appendingPathComponent("同名材料-\(i%8).txt")
            let data=Data("fixture \(i)".utf8)
            try data.write(to:file)
            var st=stat();guard lstat(file.path,&st)==0 else {throw UserIssue("fixture unavailable")}
            samples.append((file,FileStamp(st),data))
        }
        let urls=samples.map{$0.0}
        let batch=try engine.perform(.privateFile,urls:urls+Array(urls.reversed()))
        try verify(batch.count==61 && batch.issues.isEmpty && batch.state.topLevel.count==61,"A duplicate drop of 61 samples with repeated names is processed once")
        let afterRestart=NativeEngine(base:engine.store.base)
        let state=try afterRestart.store.load()
        try verify(state.entries.map(\.id)==batch.state.entries.map(\.id),"Every identity and recovery record survives a reload")
        let bytes=try Data(contentsOf:afterRestart.store.url)
        let repeated=try afterRestart.perform(.privateFile,urls:[urls[0],urls[5]])
        try verify(repeated.count==0 && repeated.issues.count==2 && (try Data(contentsOf:afterRestart.store.url))==bytes,"A repeated drop preserves exclusions and original files")
        let full=try afterRestart.perform(.privateFile,urls:[root.appendingPathComponent("试验材料-0",isDirectory:true)])
        try verify(full.state.topLevel.count==54 && full.state.entries.count==62,"A folder with eight existing records appears as one item")
        let folder=full.state.topLevel.first(where:{$0.isFolder})!
        let unwrapped=try afterRestart.perform(.undoPrivate,urls:[folder.source],expected:[folder.id])
        try verify(unwrapped.state.topLevel.count==61,"Restoring the parent makes all previous records visible again")
        let clear=try afterRestart.perform(.undoPrivate,urls:Array(urls.reversed()),expected:Set(state.entries.map(\.id)))
        try verify(clear.count==61 && clear.issues.isEmpty && clear.state.entries.isEmpty,"Restore all 61 samples in reverse order")
        var ok=true
        for (url,stamp,bytes) in samples {
            var st=stat()
            guard lstat(url.path,&st)==0 && FileStamp(st)==stamp && (st.st_mode & S_IFMT)==S_IFREG,
                try Data(contentsOf:url)==bytes else {ok=false;break}
        }
        try verify(ok,"All 61 file IDs, contents and original paths match")
        let all=fm.enumerator(at:root,includingPropertiesForKeys:nil)!.allObjects as! [URL]
        try verify(all.filter{$0.pathExtension=="txt"}.count==61 && !all.contains{$0.lastPathComponent==NativePair.directory},"No duplicate files or empty managed directories remain")
        print("Passed",checks)
    }
}
