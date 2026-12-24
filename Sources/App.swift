import AppKit
import FinderSync

final class AppDelegate:NSObject,NSApplicationDelegate {
    let engine:NativeEngine
    let model=IslandModel()
    let access:AccessSession
    lazy var island=IslandController(model,access:access)
    let defaults:UserDefaults
    let queue=DispatchQueue(label:"local.guilan.island.files",qos:.userInitiated)
    var status:NSStatusItem?
    var menuOpen=false
    var picking:NSOpenPanel?
    var alert:NSAlert?
    var quitting=false
    var initialized=false
    private let fileOpening=FileOpening()
    private var watcher:DispatchSourceFileSystemObject?
    private var pending=[MenuRequest]()
    private var noteID=UUID()
    private var loadID=UUID()
    private var recentFailure:String?
    static let lockPreference="IslandTouchLock"
    override convenience init() {self.init(engine:NativeEngine(),defaults:.standard)}
    init(engine:NativeEngine,defaults:UserDefaults) {
        self.engine=engine;self.defaults=defaults
        access=AccessSession(enabled:defaults.bool(forKey:Self.lockPreference),save:{ on in
            defaults.set(on,forKey:AppDelegate.lockPreference)
        })
        super.init()
        let language = AppLanguage.saved(in:defaults)
        Strings.shared.use(language)
        model.language = language
        model.list=defaults.bool(forKey:"IslandList")
        model.order=ViewOrder.stored(defaults.string(forKey:"IslandOrder"))
        model.event={ [weak self] e in self?.handle(e) }
    }
    func applicationDidFinishLaunching(_ notification:Notification) {
        island.holdSeconds=NotchPress.allowed(defaults.double(forKey:"NotchHoldSeconds"))
        island.soundOn={ [weak self] in self?.defaults.bool(forKey:"NotchClickMuted") != true }
        island.needsUnlock={ [weak self] in self?.authenticate(.unlock) }
        island.didOpen={ [weak self] in self?.refresh() }
        island.didClose={ [weak self] in self?.closed() }
        island.didDrop={ [weak self] urls,token in
            guard let self,self.access.permits(token) else {return false}
            return self.run(.privateFile,urls:urls)
        }
        BoardIcons.shared.warm()
        installStatus();island.start()
        NSApp.servicesProvider=self
        if let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String,
           defaults.string(forKey:"RegisteredServiceBuild") != build {
            NSUpdateDynamicServices()
            defaults.set(build,forKey:"RegisteredServiceBuild")
        }
        do {
            try engine.store.prepare()
            try engine.store.bridge.prepare()
            try? engine.store.bridge.saveLanguage(model.language)
            watcher=try engine.store.bridge.watch(on:.main) { [weak self] in self?.receiveRequests() }
            publishCurrent()
            receiveRequests()
        } catch {recentFailure=error.localizedDescription}
        initialized=true
    }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender:NSApplication)->Bool {false}
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows:Bool)->Bool {
        if initialized,!quitting,!menuOpen,picking==nil {island.show(key:true)}
        return false
    }
    func applicationShouldTerminate(_ sender:NSApplication)->NSApplication.TerminateReply {
        if quitting {return .terminateLater}
        quitting=true;watcher?.cancel();watcher=nil
        island.stop()
        queue.async {DispatchQueue.main.async {sender.reply(toApplicationShouldTerminate:true)}}
        return .terminateLater
    }
    private func closed() {
        loadID=UUID();noteID=UUID();pending.removeAll()
        fileOpening.cancelAll()
        picking?.cancel(nil)
        if let alert,NSApp.modalWindow===alert.window {NSApp.abortModal();alert.window.orderOut(nil)}
        if access.enabled {publishCurrent()}
        updateButton()
    }
    private func publishCurrent() {
        let locked=access.enabled && !access.unlocked
        queue.async { [engine] in
            if locked {try? engine.store.bridge.publish(SelectionSnapshot.locked)}
            else if let book=try? engine.store.load() {try? engine.store.bridge.publish(book.snapshot.states)}
        }
    }
    private func refresh() {
        guard access.permitsAction else {return}
        updateButton()
        let token=access.generation,req=UUID()
        loadID=req;model.loading=true
        queue.async { [self] in
            let result=Result {try engine.store.load()}
            if case .success(let book)=result {try? engine.store.bridge.publish(book.snapshot.states)}
            DispatchQueue.main.async { [self] in
                guard access.generation==token,access.unlocked,loadID==req,!quitting else {return}
                model.loading=false
                switch result {
                case .success(let book):
                    model.items=book.topLevel
                    if let recentFailure {notice(tr(.lastAction),details:recentFailure);self.recentFailure=nil}
                case .failure(let error):notice(tr(.journalFailed),details:error.localizedDescription)
                }
                drain()
            }
        }
    }
    func notice(_ text:String,details:String?=nil) {
        guard access.unlocked else {return}
        let id=UUID();noteID=id
        model.notice=text;model.detail=details
        if details==nil {
            DispatchQueue.main.asyncAfter(deadline:.now()+2.6) { [weak self] in
                guard let self,self.noteID==id else {return}
                self.clearNotice()
            }
        }
    }
    func clearNotice() {
        guard model.notice != nil || model.detail != nil else {return}
        noteID=UUID();model.notice=nil;model.detail=nil
    }
    @discardableResult
    func run(_ action:MenuAction,urls:[URL],expected:Set<UUID>?=nil)->Bool {
        guard !quitting,access.permitsAction,!model.busy,!urls.isEmpty else {return false}
        guard urls.count<=500 else {notice(tr(.smaller),details:tr(.limit));return false}
        clearNotice()
        fileOpening.cancelAll()
        model.busy=true;updateButton()
        let token=access.generation
        loadID=UUID();model.loading=false
        queue.async { [self] in
            let result=Result {try engine.perform(action,urls:urls,expected:expected,publish:false)}
            DispatchQueue.main.async { [self] in
                model.busy=false
                guard !quitting else {return}
                publishCurrent();updateButton()
                let fresh=access.permits(token)
                switch result {
                case .success(let report):
                    let message = resultMessage(restored: action.reversal, count: report.count)
                    let issue=report.issues.isEmpty ? nil : report.issues.prefix(6).joined(separator:"\n")
                    if fresh {
                        model.items=report.state.topLevel;model.resetSelection();model.selected.multiple=false
                        if !action.reversal,report.count>0 {model.query="";model.filter = .all}
                        if let issue {notice(tr(.partial, report.count, report.issues.count),details:issue)}
                        else {notice(message)}
                    } else {recentFailure=issue}
                case .failure(let error):
                    if fresh {notice(tr(.unfinished),details:error.localizedDescription)}
                    else {recentFailure=error.localizedDescription}
                }
                if !fresh && access.permitsAction {refresh()}
                drain()
            }
        }
        return true
    }

    func handle(_ event:IslandEvent) {
        guard !quitting else {return}
        switch event {
        case .collapse:island.hide();return
        case .unlock:
            guard access.phase == .locked else {return}
            authenticate(.unlock);return
        default:break
        }
        guard access.permitsAction,!model.busy else {return}
        switch event {
        case .interaction:
            defaults.set(model.list,forKey:"IslandList")
        case .pick:selectFiles()
        case .changeLock:changeLock()
        case .settings:settingsMenu()
        case .languages:languageMenu()
        case .open(let id):openItem(id,reveal:false)
        case .reveal(let id):openItem(id,reveal:true)
        case .restore(let ids):
            // Ignore a delayed menu or drag action after a filter or selection change.
            guard !ids.isEmpty,ids==model.selection else {return}
            let real=model.displayed.filter{ids.contains($0.id)}
            guard real.count==ids.count else {return}
            run(.undoPrivate,urls:real.map(\.source),expected:ids)
        case .rightClick(let id):itemMenu(id)
        case .beginDrag(let id,let point,let flags):
            clearNotice()
            island.beginGesture(id:id,point:point,flags:flags)
        case .moveDrag(let point):island.moveGesture(to:point)
        case .endDrag(let point):island.endGesture(at:point)
        case .toggleMultiple:
            clearNotice();model.searchFocused=false;model.toggleMultiple()
        case .selectAll:
            clearNotice();model.searchFocused=false;model.selectAll()
        case .clearSelection:
            clearNotice();model.resetSelection()
        case .clearNotice:clearNotice()
        case .details:
            if let text=model.detail {_ = dialog(tr(.appName),text,action:tr(.ok),cancel:false)}
        case .unlock,.collapse:break
        }
    }
    func chooseLanguage(_ next: AppLanguage) {
        guard !quitting, access.permitsAction, !model.busy, next != model.language else { return }
        clearNotice()
        Strings.shared.use(next)
        defaults.set(next.rawValue, forKey: AppLanguage.preference)
        model.language = next
        if initialized {
            island.languageChanged()
            updateButton()
        }
        let session = access.generation
        queue.async { [weak self] in
            guard let self else {return}
            do {try self.engine.store.bridge.saveLanguage(next)}
            catch {
                DispatchQueue.main.async {
                    guard self.access.permits(session), self.model.language == next, !self.quitting else {return}
                    self.notice(tr(.finderRefresh))
                }
            }
        }
    }
    func authenticate(_ intent:AccessSession.Intent) {
        guard !model.busy,!quitting,!menuOpen,picking==nil,!island.dragging else {return}
        if intent != .disable {NSApp.activate(ignoringOtherApps:true)}
        access.authenticate(intent) { [weak self] ok in
            guard let self,!self.quitting else {return}
            if !ok && intent == .unlock && self.access.cancelled {
                self.island.hide(immediate:true);return
            }
            self.updateButton()
            if ok {
                if intent == .unlock {self.island.authenticated()}
                else {
                    self.publishCurrent()
                    self.notice(self.access.enabled ? tr(.authEnabled) : tr(.authDisabled))
                }
            } else if intent != .unlock {
                self.notice(tr(.unchanged),details:self.access.message ?? tr(.tryAgain))
            }
            self.drain()
        }
    }
    private func openItem(_ id:UUID,reveal:Bool) {
        guard let item=model.items.first(where:{$0.id==id}),access.permitsAction else {return}
        let token=access.generation
        fileOpening.open(item,reveal:reveal) { [weak self] error in
            guard let self,self.access.permits(token),!self.quitting,let error else {return}
            self.notice(tr(.cannotOpen),details:error.localizedDescription)
        }
    }

    // Finder requests are untrusted IPC. Require an interactive confirmation
    // for each one, and discard requests that arrived during a locked session.
    private func receiveRequests() {
        guard !quitting else {return}
        let token=access.generation,wasLocked=access.enabled && !access.permitsAction
        queue.async { [self] in
            let requests=engine.store.bridge.take()
            if !requests.isEmpty && !wasLocked {
                DispatchQueue.main.async { [self] in
                    guard !quitting,!access.enabled || access.permits(token) else {return}
                    pending.append(contentsOf:requests)
                    drain()
                }
            }
        }
    }
    func drain() {
        guard !pending.isEmpty,!quitting,!model.busy,!menuOpen,alert==nil,picking==nil,
              access.evaluating==nil,!island.dragging else {return}
        if access.enabled && !access.permitsAction {pending.removeAll();return}
        let req=pending.removeFirst()
        guard req.valid else {drain();return}
        if !island.visible {island.show(key:true)}
        guard access.permitsAction else {return}
        let urls=req.files.map{URL(fileURLWithPath:$0,isDirectory:false)}
        let token=access.generation
        var lines=urls.prefix(3).map{($0.path as NSString).abbreviatingWithTildeInPath}
        if urls.count>3 {lines.append(tr(.more, urls.count-3))}
        let note=req.action.reversal ? tr(.undoNote) :
            tr(.picker) + " " + tr(.addNote)
        let yes=dialog(tr(.confirmCount, req.action.name, urls.count),lines.joined(separator:"\n")+"\n\n"+note,action:req.action.name)
        if yes,access.permits(token) {run(req.action,urls:urls)}
        DispatchQueue.main.async { [weak self] in self?.drain() }
    }
    @objc func chooseRecentState(_ pb:NSPasteboard,userData:String?,error:AutoreleasingUnsafeMutablePointer<NSString?>) {
        guard !quitting,access.evaluating==nil else {return}
        if !island.visible {island.show(key:true)}
        guard access.permitsAction,!model.busy else {return}
        let files=FileInput.read(pb)
        guard files.contains(where:{SelectionFilter.accepts($0)}),files.count<=500 else {
            error.pointee=tr(.limit) as NSString;return
        }
        let token=access.generation
        let point=NSEvent.mouseLocation
        queue.async { [self] in
            let choices=(try? engine.choices(files)) ?? []
            DispatchQueue.main.async { [self] in
                guard access.permits(token),!quitting else {return}
                if choices.isEmpty {notice(tr(.badSelection),details:tr(.checkSelection))}
                else {serviceMenu(choices,at:point)}
            }
        }
    }
}
