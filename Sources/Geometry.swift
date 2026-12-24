import AppKit

// Screen coordinates use the bottom-left origin. Include a narrow band under
// the camera housing so the target is reachable on every pointer setting.
struct IslandGeometry {
    let screen:NSRect
    let cutout:NSRect
    let hasCamera:Bool
    init(screen:NSRect,top:CGFloat,left:NSRect,right:NSRect) {
        self.screen=screen
        let valid = top > 0 && !left.isEmpty && !right.isEmpty && left.maxX < right.minX &&
            left.maxX >= screen.minX && right.minX <= screen.maxX &&
            right.minX-left.maxX<screen.width*0.55
        let center=valid ? (left.maxX+right.minX)/2 : screen.midX
        let width=valid ? right.minX-left.maxX : (top>0 ? 190 : 146)
        let height=top>0 ? top : 14
        hasCamera=top>0
        cutout=NSRect(x:center-width/2,y:screen.maxY-height,width:width,height:height)
    }
    init(display:NSScreen) {
        self.init(screen:display.frame,top:display.safeAreaInsets.top,
                  left:display.auxiliaryTopLeftArea ?? .zero,right:display.auxiliaryTopRightArea ?? .zero)
    }
    var hot:NSRect {
        if !hasCamera {return NSRect(x:cutout.midX-54,y:screen.maxY-5,width:108,height:5)}
        return NSRect(x:cutout.minX,y:cutout.minY-6,width:cutout.width,height:cutout.height+6)
    }
    var header:CGFloat {max(46,cutout.height+10)}
    // Keep both name and count off the camera, including on a scaled display.
    var cameraGap:CGFloat { hasCamera ? cutout.width + 12 : 0 }
    func frame(_ size:NSSize)->NSRect {
        NSRect(x:(cutout.midX-size.width/2).rounded(),y:screen.maxY-size.height,width:size.width,height:size.height)
    }
    var compact:NSRect {frame(NSSize(width:cutout.width+48,height:cutout.height+9))}
    var expanded:NSRect {
        frame(NSSize(width:min(max(656,cameraGap+408),screen.width-24),height:min(434+max(0,header-46),screen.height-32)))
    }
    var locked:NSRect {
        frame(NSSize(width:min(max(442,cutout.width+236),screen.width-24),height:min(272+max(0,header-46),screen.height-32)))
    }
}

// An intentional left-button *press* must start in the target. Ordinary
// pointer movement, entering with a drag, and a cancelled hold do not count.
struct NotchPress {
    enum Effect:Equatable {case none,click,open}
    static let choices:[TimeInterval]=[1,1.5,2,3]
    static func allowed(_ value:TimeInterval)->TimeInterval {choices.contains(value) ? value : 3}
    static func label(_ seconds:TimeInterval)->String {
        let n=allowed(seconds)
        let half = Strings.shared.current.usesComma ? "1,5" : "1.5"
        return tr(.seconds, n == 1.5 ? half : String(Int(n)))
    }
    static func fillDuration(_ seconds:TimeInterval)->TimeInterval {allowed(seconds)-0.10}
    private(set) var duration:TimeInterval = 3
    private var start:TimeInterval?
    private(set) var progress:Double=0
    var active:Bool {start != nil}
    mutating func begin(at now:TimeInterval,duration seconds:TimeInterval=3) {
        start=now;progress=0;duration=Self.allowed(seconds)
    }
    mutating func cancel() {start=nil;progress=0}
    mutating func update(inside:Bool,holding:Bool,now:TimeInterval)->Effect {
        guard let start else {return .none}
        guard inside else {cancel();return .none}
        let elapsed=max(0,now-start)
        if elapsed>=duration {self.start=nil;progress=1;return .open}
        if !holding {cancel();return elapsed<0.48 ? .click : .none}
        progress=min(1,elapsed/Self.fillDuration(duration))
        return .none
    }
}

struct OutwardDrag {
    let start:NSPoint
    let ids:Set<UUID>
    let session:UUID
    private(set) var dragging=false
    mutating func move(to point:NSPoint) {
        if hypot(start.x-point.x,start.y-point.y)>=5 {dragging=true}
    }
    func shouldRestore(at point:NSPoint,island:NSRect,access:AccessSession)->Bool {
        dragging && !ids.isEmpty && access.permits(session) && !island.insetBy(dx:-3,dy:-3).contains(point)
    }
}
