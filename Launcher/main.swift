import AppKit

// Manually launched, single-use update handoff. No login item, Apple Events,
// background helper or forced termination of other applications.
final class Starter:NSObject,NSApplicationDelegate {
    let program=Bundle.main.bundleURL.resolvingSymlinksInPath().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let expectedID="local.guilan.Recents"
    func applicationDidFinishLaunching(_ notice:Notification) {
        guard let bundle=Bundle(url:program),bundle.bundleIdentifier==expectedID,
              let exec=bundle.executableURL,FileManager.default.isExecutableFile(atPath:exec.path),
              bundle.object(forInfoDictionaryKey:"CFBundleVersion") as? String=="8" else {
            fail(tr(.launchInvalid));return
        }
        let previous=NSRunningApplication.runningApplications(withBundleIdentifier:expectedID).filter {
            $0.bundleURL?.resolvingSymlinksInPath().path == program.path && !$0.isTerminated
        }
        for app in previous {_ = app.terminate()}
        finishAfterQuit(previous,deadline:Date(timeIntervalSinceNow:6))
    }
    func finishAfterQuit(_ old:[NSRunningApplication],deadline:Date) {
        if old.allSatisfy({$0.isTerminated}) {launch();return}
        guard Date()<deadline else {
            fail(tr(.launchBusy));return
        }
        DispatchQueue.main.asyncAfter(deadline:.now()+0.15) { [self] in finishAfterQuit(old,deadline:deadline) }
    }
    func launch() {
        let c=NSWorkspace.OpenConfiguration()
        c.addsToRecentItems=false
        NSWorkspace.shared.openApplication(at:program,configuration:c) { [self] app, err in
            DispatchQueue.main.async {
                if let err {self.fail(err.localizedDescription)}
                else {NSApp.terminate(nil)}
            }
        }
    }
    func fail(_ why:String) {
        let a=NSAlert()
        a.messageText=tr(.reopen)
        a.informativeText=why
        a.addButton(withTitle:tr(.ok))
        NSApp.activate(ignoringOtherApps:true)
        a.runModal()
        NSApp.terminate(nil)
    }
}
Strings.shared.use(MenuBridge.live.readLanguage() ?? .english)
let app=NSApplication.shared
let delegate=Starter()
app.delegate=delegate
app.setActivationPolicy(.accessory)
app.run()
