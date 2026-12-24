import AppKit
import FinderSync
import Foundation
import ObjectiveC
import Darwin

@main struct IntegrationMenu {
 @MainActor static func main()throws {
    var n=0
    func ok(_ success:Bool,_ msg:String)throws {
        guard success else {throw UserIssue("FAIL "+msg)}
        n+=1; print("OK",msg)
    }
    let bundleID="local.guilan.Recents"
    func plist(_ path:String)throws->[String:Any] {
        try PropertyListSerialization.propertyList(from:Data(contentsOf:URL(fileURLWithPath:path)),format:nil) as! [String:Any]
    }
    let app=try plist("Resources/Info.plist"),ext=try plist("FinderExtension/Info.plist")
    try ok(app["LSUIElement"] as? Bool==true && app["NSMainNibFile"]==nil,"Menu bar app without a browser window")
    try ok(app["CFBundleIdentifier"] as? String==bundleID && ext["CFBundleIdentifier"] as? String==bundleID+".FinderMenu" &&
        app["CFBundleVersion"] as? String==ext["CFBundleVersion"] as? String,"Host and extension identifiers and versions match")
    let service=app["NSServices"] as! [[String:Any]]
    let msg=(service[0]["NSMessage"] as! String)+":userData:error:"
    try ok(service.count==1 && (service[0]["NSMenuItem"] as? [String:String])?["default"]==MenuAction.service && class_getInstanceMethod(AppDelegate.self,NSSelectorFromString(msg)) != nil,"Dynamic Services entry and callback match")
    let info=ext["NSExtension"] as! [String:Any]
    try ok(NSClassFromString(info["NSExtensionPrincipalClass"] as! String)===IslandFinderSync.self,"Finder can resolve the registered extension class")
    let entitlement=try plist("FinderExtension/Entitlements.plist")
    let allowed=entitlement["com.apple.security.temporary-exception.files.home-relative-path.read-write"] as? [String]
    try ok(allowed==["/Library/Application Support/"+bundleID+"/FinderMenuV3/"] && entitlement.count==2,"The sandbox exception is limited to the current bridge directory")
    try ok(MenuBridge.live.root==RuleStore(base:RuleStore.baseURL).bridge.root,"The host and extension agree on their exchange directory")
    let fm=FileManager.default
    let root=fm.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent("IslandMenu-"+UUID().uuidString)
    try fm.createDirectory(at:root,withIntermediateDirectories:false)
    defer {try? fm.removeItem(at:root)}
    let engine=NativeEngine(base:root.appendingPathComponent("state",isDirectory:true))
    let host=NSObject()
    let dir=root.appendingPathComponent("整夹",isDirectory:true)
    try fm.createDirectory(at:dir,withIntermediateDirectories:false)
    let urls=[root.appendingPathComponent("文件.pdf"),dir]
    let contents=Data("临时样本".utf8)
    try contents.write(to:urls[0]);try contents.write(to:dir.appendingPathComponent("文字.txt"))
    let one=try engine.perform(.privateFile,urls:[urls[0]])
    try ok(one.count==1,"Added Finder fixtures")
    let menuChoices=try engine.choices(urls)
    try ok(menuChoices.map(\.action)==[.privateFile,.undoPrivate],"Finder actions cover exclusion and reversal")
    try ok(MenuAction.allCases.count==2 && MenuAction(rawValue:"hide")==nil && MenuAction(rawValue:"undoHidden")==nil,"Legacy actions are absent from menus and requests")
    for (idx,choice) in menuChoices.enumerated() {
        let item=IslandFinderSync.render(choice,for:host)
        let selector=NSSelectorFromString(["makePrivate:","restorePrivate:"][idx])
        try ok(item.action==selector && item.title==["Exclude from Recents (1)…","Stop Excluding (1)…"][idx] && class_getInstanceMethod(IslandFinderSync.self,selector) != nil,"Finder menu item and target match "+choice.title)
    }
    let bridge=engine.store.bridge
    try bridge.publish(SelectionSnapshot.locked)
    try ok(bridge.readSnapshot()?.restricted==true && bridge.readSnapshot()?.states.count==1,"Locked Finder snapshot discloses no item state")
    try bridge.post(MenuRequest(.privateFile,urls:[dir]))
    try ok(bridge.take().first?.files==[dir.path] && bridge.take().isEmpty,"A folder request is delivered once")
    let raw=try Data(contentsOf:engine.store.url)
    let old=try PropertyListSerialization.propertyList(from:raw,format:nil) as! [String:Any]
    var oldItem=(old["entries"] as! [[String:Any]])[0]
    oldItem["kind"]="hidden";oldItem.removeValue(forKey:"directory")
    let legacy=try PropertyListSerialization.data(fromPropertyList:["version":2,"entries":[oldItem]],format:.binary,options:0)
    try legacy.write(to:engine.store.url,options:.atomic)
    let book=try engine.store.load()
    try ok(book.entries.first?.kind == .incognito && book.entries.first?.isFolder==false && book.entries.first?.id==one.state.entries.first?.id,"The legacy state maps to a single exclusion in memory")
    try ok(try Data(contentsOf:engine.store.url)==legacy && Data(contentsOf:urls[0])==contents,"Loading a legacy record leaves the original and journal unchanged")
    try ok(try engine.perform(.undoPrivate,urls:[urls[0]],expected:[UUID()]).count==0 && Data(contentsOf:urls[0])==contents,"Stale view identifiers cannot restore an item")
    try ok(try engine.perform(.undoPrivate,urls:[urls[0]]).count==1,"Restore a legacy record")
    let g=IslandGeometry(screen:.init(x:0,y:0,width:1728,height:1117),top:37,
            left:.init(x:0,y:1080,width:770,height:37),right:.init(x:958,y:1080,width:770,height:37))
    try ok(g.hot.contains(.init(x:864,y:1116)) && g.hot.contains(.init(x:864,y:1076)) && !g.hot.contains(.init(x:740,y:1100)),"The notch center and lower edge respond without covering adjacent menu items")
    try ok(g.locked.maxY==1117 && g.expanded.midX==864 && g.expanded.size.width==656 && g.header>37,"The content and hit area respect the camera cutout")
    try ok(g.cameraGap == 200 && (g.expanded.width - g.cameraGap - 68) / 2 >= 163,"Header leaves room on either side of the camera")
    let wide = IslandGeometry(screen:g.screen,top:37,left:.init(x:0,y:1080,width:720,height:37),right:.init(x:1008,y:1080,width:720,height:37))
    try ok((wide.expanded.width - wide.cameraGap - 68) / 2 >= 163,"Scaled camera cutout reserves space for all five controls")
    let monitor=IslandGeometry(screen:.init(x:-1500,y:310,width:1500,height:900),top:0,left:.zero,right:.zero)
    try ok(monitor.hot.midX == -750 && monitor.hot.height==5 && monitor.cameraGap==0 && monitor.expanded.maxY==1210,"A display without a notch uses a narrow top-center target")
    var press=NotchPress()
    try ok(press.update(inside:true,holding:false,now:55) == .none,"Hover alone does not open Incognito Island")
    press.begin(at:60)
    try ok(press.update(inside:true,holding:true,now:62.999) == .none && press.progress==1,"Progress finishes before the three-second opening threshold")
    try ok(press.update(inside:true,holding:true,now:63) == .open && press.update(inside:true,holding:false,now:64) == .none,"A full press triggers once and release does not produce a click")
    press.begin(at:70)
    try ok(press.update(inside:true,holding:false,now:70.1) == .click,"A short tap emits only a click")
    press.begin(at:80)
    try ok(press.update(inside:false,holding:true,now:81) == .none && press.update(inside:true,holding:true,now:84) == .none,"Leaving the target cancels a press")
    press.begin(at:90)
    try ok(press.update(inside:true,holding:false,now:92.99) == .none && !press.active,"Early release triggers neither opening nor sound")
    try ok(fm.fileExists(atPath:"/System/Library/Sounds/Tink.aiff"),"The system click sound is available")
    var auths=[MockTouch](),saved=[Bool]()
    let access=AccessSession(enabled:false,save:{saved.append($0)},make:{let check=MockTouch();auths.append(check);return check})
    var callbacks=[Bool]()
    access.present()
    try ok(access.permitsAction && auths.isEmpty,"The unlocked panel is immediately usable")
    access.authenticate(.enable) {callbacks.append($0)}
    try ok(!access.permitsAction && auths.count==1,"File actions are blocked during authentication")
    auths.last!.reply?(.failure(TouchFailure.cancelled))
    try ok(access.permitsAction && !access.enabled && saved.isEmpty,"Canceling setup keeps the unlocked preference")
    access.authenticate(.enable) {callbacks.append($0)}
    auths.last!.reply?(.success(()))
    try ok(access.enabled && saved==[true] && access.permitsAction,"Enabling the lock requires successful authentication")
    let oldSession=access.generation
    access.close();access.present()
    try ok(!access.permits(oldSession) && !access.permitsAction && access.phase == .locked,"Closing discards authorization before the next open")
    access.authenticate(.unlock) {callbacks.append($0)}
    let firstPrompt=auths.last!
    access.authenticate(.unlock) {callbacks.append($0)}
    try ok(auths.last===firstPrompt && auths.count==3,"A single open cannot start multiple authentication requests")
    access.close();access.present();firstPrompt.reply?(.success(()))
    try ok(firstPrompt.wasCancelled && access.phase == .locked && callbacks==[false,true],"A late success callback cannot reopen a closed session")
    access.authenticate(.unlock) {if !$0 && access.cancelled {access.close()}}
    auths.last!.reply?(.failure(TouchFailure.cancelled))
    try ok(access.phase == .closed && access.enabled,"Canceling Touch ID closes the panel and leaves the lock on")
    access.present()
    access.authenticate(.unlock) {callbacks.append($0)}
    auths.last!.reply?(.failure(UserIssue("未通过")))
    try ok(!access.unlocked && !access.cancelled && access.message=="未通过","Failed authentication prevents access")
    let target=FolderDropTarget(frame:NSRect(x:0,y:0,width:630,height:420))
    target.accessToken={access.permitsAction ? access.generation : nil}
    var delivered=[[URL]]()
    target.receive={ urls,token in
        guard access.permits(token) else {return false}
        delivered.append(urls);return true
    }
    let denied=GLTestDrag(urls,.copy,false)!
    try ok(target.draggingEntered(denied).isEmpty && !target.prepareForDragOperation(denied) && !target.performDragOperation(denied) && delivered.isEmpty,"The locked panel rejects all drop phases")
    access.authenticate(.unlock) {callbacks.append($0)}
    auths.last!.reply?(.success(()))
    let allowedSession=access.generation
    try ok(access.permits(allowedSession) && access.message==nil,"Successful authentication unlocks the current session")
    for mode in [false,true] {
        let ev=GLTestDrag(urls,[.generic,.copy],mode)!
        try ok(target.draggingEntered(ev) == .generic && ev.numberOfValidItemsForDrop==2 && target.hovering,"Both pasteboard formats accept files and folders")
        try ok(target.prepareForDragOperation(ev) && target.performDragOperation(ev) && delivered.last?.map(\.path)==urls.map(\.path) && !target.hovering,"The host gets one drop and Finder receives no move request")
    }
    let move=GLTestDrag(urls,.move,false)!
    try ok(target.draggingEntered(move).isEmpty && !target.performDragOperation(move),"Reject drag semantics that would let the source delete the original")
    let privateIDs=Set([UUID(),UUID()])
    var gesture=OutwardDrag(start:NSPoint(x:866,y:944),ids:privateIDs,session:allowedSession)
    let inside=NSPoint(x:768,y:932),outside=NSPoint(x:717,y:527)
    try ok(!gesture.shouldRestore(at:outside,island:g.expanded,access:access),"A click without a drag cannot restore an item")
    gesture.move(to:outside)
    try ok(gesture.shouldRestore(at:outside,island:g.expanded,access:access) && !gesture.shouldRestore(at:inside,island:g.expanded,access:access),"Release outside to restore or drag back inside to cancel")
    let ev=GLTestDrag(urls,.copy,false)!
    try ok(target.draggingEntered(ev) == .copy,"The drop session is initially valid")
    access.close();access.present()
    try ok(!target.performDragOperation(ev) && delivered.count==2 && !gesture.shouldRestore(at:outside,island:g.expanded,access:access),"Closing invalidates pending inbound and outbound drags")
    access.authenticate(.disable){callbacks.append($0)}
    try ok(access.enabled && saved==[true],"A locked session cannot disable the lock")
    access.authenticate(.unlock){callbacks.append($0)}
    auths.last!.reply?(.success(()))
    let total=auths.count
    access.authenticate(.disable){callbacks.append($0)}
    try ok(!access.enabled && saved==[true,false] && auths.count==total,"An authenticated session can disable the lock without another prompt")
    let model=IslandModel()
    let all=try engine.perform(.privateFile,urls:urls).state
    model.items=all.topLevel
    model.filter = .folder
    try ok(model.displayed.count==1 && model.displayed[0].isFolder,"Filter to folders")
    model.filter = .all;model.query="PDF"
    try ok(model.displayed.count==1 && model.displayed[0].name=="文件.pdf","Search by name and extension")
    model.query=""
    let ids=model.displayed.map(\.id)
    model.select(ids[0],modifiers:[])
    model.select(ids[1],modifiers:[.command])
    try ok(model.selection.count==2,"Command-click adds to the selection")
    model.select(ids[0],modifiers:[.command])
    try ok(model.selection==[ids[1]],"Command-click removes a single item")
    model.select(ids[0],modifiers:[])
    model.select(ids[1],modifiers:[.shift])
    try ok(model.selection==Set(ids),"Shift-click selects a range")
    model.detail="路径";model.notice="数量";model.clearSession()
    try ok(model.query.isEmpty && model.items.isEmpty && model.selection.isEmpty && model.detail==nil && model.notice==nil,"Closing clears names, notices, paths, selections and queries")
    let finished=try engine.perform(.undoPrivate,urls:urls)
    try ok(finished.count==2 && finished.state.entries.isEmpty,"All test items restored")
    let appHost=AppDelegate(engine:engine,defaults:UserDefaults(suiteName:"local.guilan.fixture."+UUID().uuidString)!)
    func awaitHost() -> Bool {
        let end=Date(timeIntervalSinceNow:5)
        while appHost.model.busy && Date()<end {
            RunLoop.current.run(until:Date(timeIntervalSinceNow:0.01))
        }
        return !appHost.model.busy
    }
    try ok(!appHost.run(.privateFile,urls:urls),"The closed host rejects operations")
    appHost.access.present()
    try ok(appHost.run(.privateFile,urls:urls) && awaitHost() && appHost.model.items.count==2,"The host serializes a mixed drop and updates the panel")
    let selected=Set(appHost.model.items.map(\.id))
    appHost.handle(.toggleMultiple)
    try ok(appHost.model.selected.multiple && appHost.model.notice==nil,"Multi-Select starts checking items and clears the previous notice")
    appHost.handle(.selectAll)
    try ok(appHost.model.selection==selected && selected.count==2,"Select All includes files and folders")
    appHost.handle(.clearSelection)
    try ok(appHost.model.selection.isEmpty && appHost.model.selected.multiple,"Deselect All keeps multiple selection enabled")
    appHost.model.filter = .folder
    appHost.handle(.selectAll)
    try ok(appHost.model.selection.count==1 && appHost.model.displayed.first?.isFolder==true,"Select All inside the folder filter includes only the folder")
    appHost.handle(.restore(selected))
    try ok(!appHost.model.busy && (try engine.store.load()).entries.count==2,"Changing filters invalidates the old group restore request")
    appHost.model.filter = .all
    appHost.handle(.selectAll)
    appHost.handle(.restore(appHost.model.selection))
    try ok(awaitHost() && appHost.model.items.isEmpty && (try engine.store.load()).entries.isEmpty,"Restore the visible batch and clear selection")
    try ok(!appHost.model.selected.multiple && appHost.model.selection.isEmpty,"Batch restore returns to normal mode")
    try ok(try Data(contentsOf:urls[0])==contents && Data(contentsOf:dir.appendingPathComponent("文字.txt"))==contents,"Test contents are unchanged")
    appHost.queue.sync {}
    print("Passed",n)
    try InteractionChecks.run()
    print("Passed",try LanguageChecks.run())
 }
}
final class MockTouch:FingerprintCheck {
    var reply:((Result<Void,Error>)->Void)?
    var wasCancelled=false
    func begin(_ reason:String,completion:@escaping(Result<Void,Error>)->Void) {reply=completion}
    func cancel() {wasCancelled=true}
}
