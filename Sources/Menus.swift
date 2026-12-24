import AppKit
import FinderSync

private final class ActionItem:NSMenuItem {
    var run:(()->Void)?
    init(_ title:String,symbol:String?,enabled:Bool,run:(()->Void)?) {
        super.init(title:title,action:#selector(execute),keyEquivalent:"")
        target=self;self.run=run;self.isEnabled=enabled
        if let symbol {image=NSImage(systemSymbolName:symbol,accessibilityDescription:nil)}
    }
    required init(coder:NSCoder) {fatalError("init(coder:) unavailable")}
    @objc private func execute() {
        guard isEnabled,let run else {return}
        DispatchQueue.main.async {run()}
    }
}

extension AppDelegate {
    func installStatus() {
        let item=NSStatusBar.system.statusItem(withLength:32)
        status=item
        guard let button=item.button else {return}
        button.setAccessibilityLabel(tr(.statusA11y))
        button.target=self;button.action = #selector(statusClicked)
        let target=FolderDropTarget(frame:button.bounds)
        target.statusItem=true
        target.click={ [weak self] in self?.statusClicked() }
        target.context={ [weak self] in self?.settingsMenu(fromStatus:true) }
        island.configure(target)
        button.addSubview(target)
        updateButton()
    }
    func updateButton() {
        guard let b=status?.button else {return}
        b.setAccessibilityLabel(tr(.statusA11y))
        let secured=access.enabled && !access.unlocked
        let symbol=secured ? "lock.fill" : (model.busy ? "hourglass" : "square.stack.3d.up")
        b.image=NSImage(systemSymbolName:symbol,accessibilityDescription:tr(.appName)) ?? NSImage(systemSymbolName:"folder",accessibilityDescription:tr(.appName))
        b.image?.isTemplate=true
        b.toolTip=secured ? tr(.statusLocked) : tr(.statusTip, NotchPress.label(island.holdSeconds))
    }
    @objc private func statusClicked() {
        guard !quitting,alert==nil,picking==nil,!menuOpen else {return}
        if island.visible {island.hide()} else {island.show(key:true)}
    }
    private func makeMenu()->NSMenu {
        let menu=NSMenu(title:tr(.appName));menu.autoenablesItems=false
        return menu
    }
    private func row(_ title:String,_ icon:String?=nil,enabled:Bool=true,_ run:(()->Void)?=nil)->NSMenuItem {
        ActionItem(title,symbol:icon,enabled:enabled,run:run)
    }
    private func present(_ menu:NSMenu,at point:NSPoint?=nil) {
        guard !quitting,!menuOpen,alert==nil,picking==nil else {return}
        menuOpen=true;island.paused=true
        menu.popUp(positioning:nil,at:point ?? NSEvent.mouseLocation,in:nil)
        menuOpen=false;island.paused=false
        DispatchQueue.main.async { [weak self] in self?.drain() }
    }
    func languageChoices() -> NSMenu {
        let menu = makeMenu()
        let token = access.generation
        for language in AppLanguage.allCases {
            let item = row(language.name) { [weak self] in
                guard let self, self.access.permits(token) else {return}
                self.chooseLanguage(language)
            }
            item.state = model.language == language ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func sortChoices() -> NSMenu {
        let menu = makeMenu()
        let token = access.generation
        for criterion in ViewOrder.allCases {
            let item = row(criterion.label) { [weak self] in
                guard let self, self.access.permits(token) else {return}
                self.model.order = criterion
                self.defaults.set(criterion.rawValue, forKey: "IslandOrder")
            }
            item.state = model.order == criterion ? .on : .off
            menu.addItem(item)
        }
        return menu
    }

    func languageMenu() {
        guard access.permitsAction, !model.busy, !island.dragging else {return}
        present(languageChoices())
    }

    func settingsMenu(fromStatus:Bool=false) {
        guard !quitting,access.evaluating==nil,!island.dragging else {return}
        if !island.visible && !access.enabled {island.show(key:true)}
        let menu=makeMenu()
        if access.permitsAction {
            let token=access.generation
            if fromStatus {
                menu.addItem(row(tr(.add) + "…","plus",enabled:!model.busy) { [weak self] in
                    if self?.access.permits(token)==true {self?.selectFiles()}
                })
                menu.addItem(.separator())
            }
            menu.addItem(row(access.enabled ? tr(.disableLock) + "…" : tr(.enableLock) + "…",access.enabled ? "lock.open" : "touchid",enabled:!model.busy) { [weak self] in
                if self?.access.permits(token)==true {self?.changeLock()}
            })
            if access.enabled {
                menu.addItem(row(tr(.lockNow),"lock") { [weak self] in
                    if self?.access.permits(token)==true {self?.island.hide()}
                })
            }
            let language = row(tr(.language), "globe", enabled: !model.busy)
            language.submenu = languageChoices()
            menu.addItem(language)
            let durationMenu=makeMenu()
            let duration=row(tr(.holdDuration),"timer")
            for seconds in NotchPress.choices {
                let item=row(NotchPress.label(seconds)) { [weak self] in
                    guard let self,self.access.permits(token) else {return}
                    self.defaults.set(seconds,forKey:"NotchHoldSeconds")
                    self.island.holdSeconds=seconds
                    self.updateButton()
                    self.notice(tr(.holdChanged, NotchPress.label(seconds)))
                }
                item.state=(seconds==island.holdSeconds) ? .on : .off
                durationMenu.addItem(item)
            }
            duration.submenu=durationMenu;menu.addItem(duration)
            let sound=row(tr(.tapSound),"speaker.wave.2") { [weak self] in
                guard let self,self.access.permits(token) else {return}
                let mute = !self.defaults.bool(forKey:"NotchClickMuted")
                self.defaults.set(mute,forKey:"NotchClickMuted")
                self.notice(mute ? tr(.soundOff) : tr(.soundOn))
            }
            sound.state=defaults.bool(forKey:"NotchClickMuted") ? .off : .on
            menu.addItem(sound)
            let parent=row(tr(.sort),"arrow.up.arrow.down")
            parent.submenu=sortChoices()
            menu.addItem(parent)
            menu.addItem(.separator())
            let enabled=FIFinderSyncController.isExtensionEnabled
            menu.addItem(row(enabled ? tr(.manageFinder) : tr(.enableFinder),"cursorarrow.click.2") { [weak self] in
                guard let self,self.access.permits(token) else {return}
                self.island.hide()
                FIFinderSyncController.showExtensionManagementInterface()
            })
            menu.addItem(row(tr(.help),"questionmark.circle") { [weak self] in
                guard let self,self.access.permits(token) else {return}
                let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? ""
                _=self.dialog(tr(.appName) + " " + version,[tr(.helpUse, NotchPress.label(self.island.holdSeconds)), tr(.helpSelect), tr(.helpStorage), tr(.lockScope)].joined(separator:"\n\n"),action:tr(.ok),cancel:false)
            })
        } else {
            menu.addItem(row(tr(.unlockApp),"touchid") { [weak self] in self?.island.show(key:true) })
        }
        menu.addItem(.separator())
        menu.addItem(row(tr(.quit),"power") {NSApp.terminate(nil)})
        present(menu)
    }
    func serviceMenu(_ choices:[MenuChoice],at point:NSPoint) {
        let menu=makeMenu(),token=access.generation
        for choice in choices {
            menu.addItem(row(choice.title,choice.action.symbol) { [weak self] in
                guard let self,self.access.permits(token) else {return}
                self.run(choice.action,urls:choice.urls)
            })
        }
        present(menu,at:point)
    }
    func itemMenu(_ id:UUID) {
        guard access.permitsAction,!model.busy else {return}
        model.select(id,modifiers:[],keepGroup:true)
        guard model.selection.contains(id) else {return}
        let menu=makeMenu(),token=access.generation,ids=model.selection
        if ids.count==1 {
            menu.addItem(row(tr(.open),"arrow.up.forward.square") { [weak self] in
                if self?.access.permits(token)==true {self?.handle(.open(id))}
            })
            menu.addItem(row(tr(.reveal),"folder") { [weak self] in
                if self?.access.permits(token)==true {self?.handle(.reveal(id))}
            })
            menu.addItem(.separator())
        }
        let all=ids.count==model.displayed.count
        menu.addItem(row(all ? tr(.clearAll) : tr(.allResults),"checkmark.circle") { [weak self] in
            guard let self,self.access.permits(token) else {return}
            self.handle(all ? .clearSelection : .selectAll)
        })
        menu.addItem(.separator())
        menu.addItem(row(ids.count>1 ? tr(.restoreCount, ids.count) : tr(.restore),"arrow.uturn.backward") { [weak self] in
            if self?.access.permits(token)==true {self?.handle(.restore(ids))}
        })
        present(menu)
    }
    func dialog(_ title:String,_ body:String,action:String,cancel:Bool=true)->Bool {
        guard !quitting,alert==nil,access.permitsAction else {return false}
        let a=NSAlert()
        let token=access.generation
        a.messageText=title;a.informativeText=body
        a.addButton(withTitle:action)
        if cancel {a.addButton(withTitle:tr(.cancel)).keyEquivalent="\u{1b}"}
        alert=a;island.paused=true
        NSApp.activate(ignoringOtherApps:true)
        a.window.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+5)
        let response=a.runModal()
        alert=nil;island.paused=false
        return response == .alertFirstButtonReturn && access.permits(token)
    }
    func changeLock() {
        guard access.permitsAction,!model.busy,!quitting else {return}
        let enabled=access.enabled
        let message=enabled ?
            tr(.disableExplain) :
            tr(.enableExplain) + "\n\n" + tr(.lockScope)
        if dialog(enabled ? tr(.unlockPrompt) : tr(.lockPrompt),message,action:enabled ? tr(.confirmDisable) : tr(.confirmEnable)) {
            authenticate(enabled ? .disable : .enable)
        }
    }
    func selectFiles() {
        guard !quitting,picking==nil,!model.busy,access.permitsAction else {return}
        let p=NSOpenPanel()
        let token=access.generation
        p.title=tr(.addTitle);p.prompt=tr(.exclude)
        p.message=tr(.picker)
        p.canChooseDirectories=true;p.canChooseFiles=true;p.allowsMultipleSelection=true
        p.resolvesAliases=false;p.canCreateDirectories=false
        picking=p;island.paused=true
        NSApp.activate(ignoringOtherApps:true)
        p.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+5)
        p.begin { [weak self] response in
            guard let self else {return}
            self.picking=nil;self.island.paused=false
            if response == .OK,self.access.permits(token) {self.run(.privateFile,urls:p.urls)}
            self.drain()
        }
    }
}
