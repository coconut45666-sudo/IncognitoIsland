import AppKit
import FinderSync
import Foundation

@objc(GuiLanFinderSync)
final class GuiLanFinderSync: FIFinderSync {
    private let bridge = MenuBridge.live
    private let controller = FIFinderSyncController.default()

    override init() {
        super.init()
        // Finder requires directory URLs to offer its context menu. Registration
        // alone does not grant file access. No badge requests or folder scans.
        let recents=URL(fileURLWithPath:"/System/Library/CoreServices/Finder.app/Contents/Resources/MyLibraries/myDocuments.cannedSearch",isDirectory:true)
        controller.directoryURLs = [MenuBridge.userHome, URL(fileURLWithPath:"/Volumes",isDirectory:true),recents]
    }
    private var container:URL {
        Bundle.main.bundleURL.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    }
    private func choices(for all:[URL], snapshot:SelectionSnapshot)->[MenuChoice] {
        MenuChoice.choices(for:all) { snapshot.state(of:$0) }
    }
    private func buildItem(_ choice:MenuChoice) -> NSMenuItem {
        Self.render(choice,for:self)
    }
    static func render(_ choice:MenuChoice,for target:AnyObject)->NSMenuItem {
        let action:Selector
        switch choice.action {
        case .privateFile: action = #selector(GuiLanFinderSync.makePrivate(_:))
        case .undoPrivate: action = #selector(GuiLanFinderSync.restorePrivate(_:))
        }
        let title=choice.title + "…"
        let item=NSMenuItem(title:title,action:action,keyEquivalent:"")
        item.target=target
        item.representedObject=choice.urls
        item.image=NSImage(systemSymbolName:choice.action.symbol,accessibilityDescription:choice.action.name)
        item.toolTip=tr(.finderHint)
        return item
    }
    override func menu(for menuKind:FIMenuKind)->NSMenu? {
        Strings.shared.use(bridge.readLanguage() ?? .english)
        let result=NSMenu(title:tr(.appName))
        guard menuKind == .contextualMenuForItems else {return nil}
        let all=controller.selectedItemURLs() ?? []
        guard all.contains(where:{SelectionFilter.accepts($0)}) else {return nil}
        if let snapshot=bridge.readSnapshot() {
            if snapshot.restricted {
                let note=NSMenuItem(title:tr(.unlockFirst),action:nil,keyEquivalent:"")
                note.image=NSImage(systemSymbolName:"lock.fill",accessibilityDescription:tr(.locked))
                note.isEnabled=false;result.addItem(note)
            } else {
                for choice in choices(for:all,snapshot:snapshot) {result.addItem(buildItem(choice))}
            }
        } else {
            // Never guess a protected file's state if the extension was denied
            // access to the shared snapshot. The host can still resolve it.
            let item=NSMenuItem(title:tr(.serviceTitle),action:#selector(showService(_:)),keyEquivalent:"")
            item.target=self; item.representedObject=all.filter{SelectionFilter.accepts($0)}
            result.addItem(item)
        }
        return result.items.isEmpty ? nil : result
    }
    @objc private func makePrivate(_ item:NSMenuItem) { perform(.privateFile,item) }
    @objc private func restorePrivate(_ item:NSMenuItem) { perform(.undoPrivate,item) }
    @objc private func showService(_ item:NSMenuItem) {
        let selected = (item.representedObject as? [URL]) ?? controller.selectedItemURLs() ?? []
        service(selected.filter{ SelectionFilter.accepts($0) })
    }
    private func perform(_ action:MenuAction,_ item:NSMenuItem) {
        if let group=item.representedObject as? [URL], !group.isEmpty {
            send(action,urls:group)
        } else if let snapshot=bridge.readSnapshot() {
            let selected=choices(for:controller.selectedItemURLs() ?? [],snapshot:snapshot)
            if let group=selected.first(where:{$0.action==action}) {send(action,urls:group.urls)}
        } else { showService(item) }
    }
    private func launchHost() {
        let cfg=NSWorkspace.OpenConfiguration()
        cfg.activates=false; cfg.addsToRecentItems=false
        NSWorkspace.shared.openApplication(at:container,configuration:cfg,completionHandler:nil)
    }
    private func service(_ urls:[URL]) {
        guard !urls.isEmpty else {launchHost();return}
        let pb=NSPasteboard.withUniqueName()
        defer {pb.releaseGlobally()}
        pb.writeObjects(urls as [NSURL])
        if !NSPerformService(MenuAction.service,pb) {launchHost()}
    }
    private func send(_ action:MenuAction,urls:[URL]) {
        do {
            try bridge.post(MenuRequest(action,urls:urls))
            if NSRunningApplication.runningApplications(withBundleIdentifier:"local.guilan.Recents").isEmpty {launchHost()}
        } catch {
            service(urls)
        }
    }
}
