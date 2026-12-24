import SwiftUI
import AppKit

final class IslandPanel:NSPanel {
    var interactive=true
    override var canBecomeKey:Bool {interactive}
    override var canBecomeMain:Bool {false}
    override func constrainFrameRect(_ frameRect:NSRect,to screen:NSScreen?)->NSRect {frameRect}
    init(passive:Bool=false) {
        super.init(contentRect:NSRect(x:0,y:0,width:1,height:1),
                   styleMask:[.borderless,.nonactivatingPanel],backing:.buffered,defer:false)
        interactive = !passive
        isOpaque=false;backgroundColor = .clear;hasShadow = !passive
        isReleasedWhenClosed=false;hidesOnDeactivate=false
        animationBehavior = .none;isMovable=false;ignoresMouseEvents=passive
        acceptsMouseMovedEvents = !passive
        isFloatingPanel=true;becomesKeyOnlyIfNeeded=false
        level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+(passive ? 4 : 2))
        collectionBehavior=[.canJoinAllSpaces,.stationary,.fullScreenAuxiliary,.ignoresCycle]
        isExcludedFromWindowsMenu=true;isRestorable=false
        appearance=NSAppearance(named:.darkAqua)
        title=tr(.appName)
    }
}

final class IslandController {
    let access:AccessSession
    let model:IslandModel
    private let window=IslandPanel(), indicator=IslandPanel(passive:true),badge=IslandPanel(passive:true)
    private let trigger=IslandPanel(passive:true)
    private let hotspot=FolderDropTarget(frame:.zero)
    private let progress=ProgressBand(frame:.zero)
    private let stage:MotionStage
    var holdSeconds:TimeInterval=3 {
        didSet {hotspot.setAccessibilityLabel(tr(.holdA11y, NotchPress.label(holdSeconds)))}
    }
    private let dropper=FolderDropTarget(frame:.zero)
    private var display:IslandGeometry?
    private var press=NotchPress()
    private var dragWatchdog:Timer?
    private var wasOpenOnPress=false
    private var pulseSound:NSSound?
    var soundOn:()->Bool={true}
    var needsUnlock:(()->Void)?
    private var timer:Timer?
    private var observers=[NSObjectProtocol]()
    private var keyMonitor:Any?
    private var drag:OutwardDrag?
    private var releaseAction:IslandModel.Release = .keep
    private var lastOutside:Bool?
    private var outsideDownAt:TimeInterval?
    var paused=false
    var didOpen:(()->Void)?
    var didClose:(()->Void)?
    var didDrop:(([URL],UUID)->Bool)?
    var visible:Bool {access.phase != .closed}
    var dragging:Bool {drag?.dragging==true}
    var frame:NSRect {window.frame}
    private var now:TimeInterval {CACurrentMediaTime()}
    private var reduceMotion:Bool {NSWorkspace.shared.accessibilityDisplayShouldReduceMotion}
    init(_ model:IslandModel,access:AccessSession) {
        self.model=model; self.access=access
        let host=NSHostingView(rootView:IslandView(model:model,access:access))
        host.safeAreaRegions=[];host.sizingOptions=[]
        stage=MotionStage(content:host)
        indicator.contentView=progress
        window.contentView=dropper
        dropper.addSubview(stage)
        stage.frame=dropper.bounds
        configure(dropper)
        trigger.level=NSWindow.Level(rawValue:NSWindow.Level.statusBar.rawValue+3)
        trigger.ignoresMouseEvents=false
        hotspot.notch=true
        hotspot.click={ [weak self] in self?.pressBegan() }
        hotspot.moved={ [weak self] point in self?.pressMoved(point) }
        hotspot.released={ [weak self] point in self?.pressEnded(point) }
        hotspot.setAccessibilityElement(true)
        hotspot.setAccessibilityRole(.button)
        hotspot.setAccessibilityLabel(tr(.holdA11y, NotchPress.label(holdSeconds)))
        trigger.contentView=hotspot
        configure(hotspot)
    }
    func languageChanged() {
        window.title = tr(.appName)
        hotspot.setAccessibilityLabel(tr(.holdA11y, NotchPress.label(holdSeconds)))
    }
    func configure(_ target:FolderDropTarget) {
        target.entered={ [weak self] in
            guard let self else {return}
            if !self.visible && !self.access.enabled {self.show()}
        }
        target.accessToken={ [weak self] in
            guard let self,self.access.permitsAction,!self.model.busy,!self.paused,
                  !self.dragging else {return nil}
            return self.access.generation
        }
        target.hover={ [weak self] hovering in
            guard let self else {return}
            self.model.receiving=hovering && self.access.permitsAction
        }
        target.receive={ [weak self] urls,token in
            guard let self,self.access.permits(token),!self.model.busy,!self.paused else {return false}
            return self.didDrop?(urls,token)==true
        }
    }
    private func findDisplay() {
        let screens=NSScreen.screens
        if let chosen=screens.first(where:{$0.safeAreaInsets.top>0}) ?? screens.first {
            let current=IslandGeometry(display:chosen)
            display=current
            trigger.setFrame(current.hot,display:true)
            trigger.orderFrontRegardless()
            if visible {
                model.header=current.header
                model.cameraGap=current.cameraGap
                let frame=access.unlocked ? current.expanded : current.locked
                window.setFrame(frame,display:false);stage.frame=dropper.bounds
                stage.settle(IslandSilhouette(size:frame.size,radius:26),show:true)
                window.invalidateShadow()
            }
        } else {display=nil;trigger.orderOut(nil);hide(immediate:true)}
    }
    func start() {
        findDisplay()
        let ws=NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification,NSWorkspace.screensDidSleepNotification,
                     NSWorkspace.sessionDidResignActiveNotification] {
            observers.append(ws.addObserver(forName:name,object:nil,queue:.main) { [weak self] _ in self?.hide(immediate:true) })
        }
        let center=DistributedNotificationCenter.default()
        observers.append(center.addObserver(forName:NSNotification.Name("com.apple.screenIsLocked"),object:nil,queue:.main) { [weak self] _ in self?.hide(immediate:true) })
        observers.append(NotificationCenter.default.addObserver(forName:NSApplication.didChangeScreenParametersNotification,object:nil,queue:.main) { [weak self] _ in
            self?.cancelPress();self?.cancelGesture();self?.findDisplay()
        })
        keyMonitor=NSEvent.addLocalMonitorForEvents(matching:.keyDown) { [weak self] e in
            self?.key(e)==true ? nil : e
        }
    }
    func stop() {
        hide(immediate:true);trigger.orderOut(nil);cancelPress()
        if let keyMonitor {NSEvent.removeMonitor(keyMonitor);self.keyMonitor=nil}
        for key in observers {
            NotificationCenter.default.removeObserver(key)
            NSWorkspace.shared.notificationCenter.removeObserver(key)
            DistributedNotificationCenter.default().removeObserver(key)
        }
        observers=[]
    }
    private func cancelPress() {
        press.cancel()
        timer?.invalidate();timer=nil
        indicator.orderOut(nil)
    }
    private func pressBegan() {
        guard !paused,access.evaluating==nil,!dragging,let display else {return}
        cancelPress()
        wasOpenOnPress=visible
        let timestamp=now
        press.begin(at:timestamp,duration:holdSeconds)
        if !visible {
            indicator.setFrame(display.compact,display:false)
            progress.begin(since:timestamp,duration:press.duration)
            indicator.orderFrontRegardless()
        }
        let clock=Timer(timeInterval:1.0/60.0,repeats:true){[weak self] _ in
            guard let self else {return}
            if (NSEvent.pressedMouseButtons & 1)==0 {
                // Let the native mouseUp dispatch before cancelling a lost press.
                if self.press.active {
                    DispatchQueue.main.asyncAfter(deadline:.now()+0.08) { [weak self] in
                        if self?.press.active==true && (NSEvent.pressedMouseButtons & 1)==0 {self?.cancelPress()}
                    }
                }
                return
            }
            self.pressMoved(NSEvent.mouseLocation)
        }
        RunLoop.main.add(clock,forMode:.common)
        timer=clock
    }
    private func inside(_ point:NSPoint)->Bool {
        guard let display else {return false}
        return display.hot.insetBy(dx:-0.5,dy:-0.5).contains(point)
    }
    private func pressMoved(_ point:NSPoint) {
        guard press.active else {return}
        let effect=press.update(inside:inside(point),holding:true,now:now)
        if effect == .open || !press.active {completePress(effect);return}
    }
    private func pressEnded(_ point:NSPoint) {
        guard press.active else {return}
        let effect=press.update(inside:inside(point),holding:false,now:now)
        completePress(effect)
    }
    private func completePress(_ effect:NotchPress.Effect) {
        guard !paused,access.evaluating==nil else {cancelPress();return}
        if effect == .open && !wasOpenOnPress && !visible {
            timer?.invalidate();timer=nil
            progress.finish()
            show(key:true,fromPress:true)
            return
        }
        cancelPress()
        if effect == .click && soundOn() {
            let systemTink=URL(fileURLWithPath:"/System/Library/Sounds/Tink.aiff")
            if pulseSound==nil {pulseSound=NSSound(contentsOf:systemTink,byReference:true)}
            if let pulseSound {
                if pulseSound.isPlaying {pulseSound.stop()}
                pulseSound.volume=0.55
                pulseSound.play()
            }
        }
        if effect == .click && wasOpenOnPress && visible {hide()}
    }
    // A file drag can open an unguarded destination immediately. A locked
    // island accepts no file names until the user deliberately unlocks it.
    func show(key:Bool=false,fromPress:Bool=false) {
        if visible {
            if key {window.makeKey()}
            return
        }
        if display==nil {findDisplay()}
        guard let display else {cancelPress();return}
        if !fromPress {cancelPress()}
        let initial=stage.current(fallback:IslandSilhouette(size:display.compact.size,radius:15))
        let frame=access.enabled ? display.locked : display.expanded
        let destination=IslandSilhouette(size:frame.size,radius:26)
        window.ignoresMouseEvents=false
        window.setFrame(frame,display:false)
        stage.frame=dropper.bounds
        stage.prime(initial)
        model.header=display.header
        model.cameraGap=display.cameraGap
        window.orderFrontRegardless()
        access.present()
        let session=access.generation
        stage.play(Unfold(from:initial,to:destination,closing:false),animated:!reduceMotion) { [weak self] in
            guard let self,self.access.generation==session else {return}
            self.window.invalidateShadow()
        }
        // Keep the filled band above the initial matching black frame, then
        // hand off to the compositor. Never flash a blank gap between windows.
        if fromPress {
            let ready=DispatchTime.now()+0.032
            DispatchQueue.main.asyncAfter(deadline:ready) { [weak self] in
                guard let self,self.access.generation==session,!self.press.active else {return}
                self.indicator.orderOut(nil)
            }
        }
        if key {window.makeKey()}
        if access.unlocked {didOpen?()}
        else {
            DispatchQueue.main.async { [weak self] in
                guard let self,self.access.generation==session,self.access.phase == .locked else {return}
                self.needsUnlock?()
            }
        }
    }
    func authenticated() {
        guard let display,visible,access.permitsAction else {return}
        let start=stage.current(fallback:IslandSilhouette(size:display.locked.size,radius:26))
        let target=IslandSilhouette(size:display.expanded.size,radius:26)
        window.setFrame(display.expanded,display:false)
        stage.frame=dropper.bounds
        stage.prime(start)
        stage.play(Unfold(from:start,to:target,closing:false),animated:!reduceMotion) { [weak self] in
            self?.window.invalidateShadow()
        }
        window.makeKey()
        didOpen?()
    }
    func hide(immediate:Bool=false) {
        cancelPress()
        guard visible else {
            if immediate {finishHiding()}
            return
        }
        let begin=stage.current(fallback:IslandSilhouette(size:window.frame.size,radius:26))
        let end=IslandSilhouette(size:display?.compact.size ?? CGSize(width:190,height:40),radius:15)
        cancelGesture();dropper.resetDrop();hotspot.resetDrop()
        // Clear authorization and names at the beginning of collapse, leaving
        // only the unlabelled black outline for the close transition.
        window.ignoresMouseEvents=true
        access.close();model.clearSession()
        window.makeFirstResponder(nil)
        didClose?()
        let token=access.generation
        stage.play(Unfold(from:begin,to:end,closing:true),animated:!immediate && !reduceMotion) { [weak self] in
            guard let self,self.access.generation==token,!self.visible else {return}
            self.finishHiding()
        }
    }
    private func finishHiding() {window.orderOut(nil)}
    func beginGesture(id:UUID,point:NSPoint,flags:NSEvent.ModifierFlags) {
        guard access.permitsAction,!model.busy,!paused else {return}
        if drag != nil {cancelGesture()}
        if model.searchFocused {model.searchFocused=false}
        releaseAction=model.press(id,flags:flags)
        guard model.selection.contains(id) else {return}
        drag=OutwardDrag(start:point,ids:model.selection,session:access.generation)
        outsideDownAt=nil
    }
    private func watchRelease() {
        guard dragWatchdog==nil else {return}
        let clock=Timer(timeInterval:0.12,repeats:true) { [weak self] _ in
            guard let self,self.drag != nil else {return}
            if (NSEvent.pressedMouseButtons & 1)==0 {
                if self.outsideDownAt==nil {self.outsideDownAt=self.now}
                if self.now-(self.outsideDownAt ?? self.now)>0.25 {self.cancelGesture()}
            } else {self.outsideDownAt=nil}
        }
        RunLoop.main.add(clock,forMode:.common);dragWatchdog=clock
    }
    func moveGesture(to point:NSPoint) {
        guard var current=drag,access.permits(current.session) else {return}
        current.move(to:point);drag=current
        guard current.dragging else {return}
        let out=current.shouldRestore(at:point,island:window.frame,access:access)
        if lastOutside==nil {watchRelease()}
        if lastOutside != out {
            lastOutside=out
            model.departing=true;model.outside=out
            let preview=NSHostingView(rootView:RestoreBadge(count:current.ids.count,outside:out))
            preview.sizingOptions=[]
            badge.contentView=preview
        }
        let screen=NSScreen.screens.first{$0.frame.contains(point)}?.frame ?? window.frame
        let x=max(screen.minX,min(screen.maxX-204,point.x-90))
        let y=point.y-53<screen.minY ? point.y+9 : point.y-53
        badge.setFrame(NSRect(x:x,y:y,width:204,height:43),display:true)
        if !badge.isVisible {badge.orderFrontRegardless()}
    }
    func endGesture(at point:NSPoint) {
        guard let current=drag else {return}
        let restore=current.shouldRestore(at:point,island:window.frame,access:access)
        model.release(releaseAction,dragged:current.dragging)
        cancelGesture()
        if restore {model.event(.restore(current.ids))}
    }
    func cancelGesture() {
        dragWatchdog?.invalidate();dragWatchdog=nil
        if lastOutside != nil {badge.orderOut(nil);badge.contentView=nil}
        drag=nil;lastOutside=nil;releaseAction = .keep;outsideDownAt=nil
        if model.departing {model.departing=false;model.outside=false}
    }
    private func key(_ event:NSEvent)->Bool {
        guard visible,!paused,window.isKeyWindow || dragging else {return false}
        if event.keyCode==53 {
            if dragging {cancelGesture()}
            else if model.searchFocused && !model.query.isEmpty {model.query=""}
            else {hide()}
            return true
        }
        guard access.permitsAction,!model.busy,!dragging else {return false}
        if event.modifierFlags.contains(.command) {
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "f":model.requestFind+=1;return true
            case "a" where !model.searchFocused || model.query.isEmpty:
                model.event(event.modifierFlags.contains(.shift) ? .clearSelection : .selectAll)
                return true
            case "o" where !model.searchFocused:model.event(.pick);return true
            default:return false
            }
        }
        if model.searchFocused {return false}
        let extend=event.modifierFlags.contains(.shift)
        switch event.keyCode {
        case 123:model.navigate(-1,extend:extend)
        case 124:model.navigate(1,extend:extend)
        case 125:model.navigate(model.list ? 1 : 5,extend:extend)
        case 126:model.navigate(model.list ? -1 : -5,extend:extend)
        case 36,76:
            if model.selection.count==1,let id=model.selection.first {model.event(.open(id))}
        default:return false
        }
        return true
    }
}
