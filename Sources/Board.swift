import SwiftUI
import AppKit
import Combine

// Single native drawing surface. There are no per-file hosting views, focus
// bindings, gesture recognizers or implicit layout animations on selection.
struct BoardLayout {
    let width:CGFloat
    let list:Bool
    var columns:Int {list ? 1 : 5}
    var step:CGFloat {list ? 45 : 129}
    var top:CGFloat {list ? 7 : 14}
    var inset:CGFloat {list ? 10 : 12}
    var gap:CGFloat {list ? 0 : 5}
    var slot:CGFloat {max(1,(width-inset*2+gap)/CGFloat(columns))}
    func height(_ count:Int)->CGFloat {top*2+step*CGFloat((count+columns-1)/columns)-(list ? 2 : 10)}
    func rect(_ i:Int)->NSRect {
        NSRect(x:inset+CGFloat(i%columns)*slot,y:top+CGFloat(i/columns)*step,width:slot-gap,height:list ? 43 : 119)
    }
    func index(_ point:NSPoint,count:Int)->Int? {
        guard point.x>=inset,point.y>=top else {return nil}
        let c=Int((point.x-inset)/slot)
        guard c<columns else {return nil}
        let i=Int((point.y-top)/step)*columns+c
        return i<count && rect(i).contains(point) ? i : nil
    }
    func visible(_ bounds:NSRect,count:Int)->Range<Int> {
        let f=max(0,Int(floor((bounds.minY-top)/step)))*columns
        let l=max(0,Int(ceil((bounds.maxY-top)/step)))*columns
        return min(count,f)..<min(count,max(l,f))
    }
}

@MainActor final class BoardIcons {
    static let shared=BoardIcons()
    private(set) var glyph=[String:NSImage]()
    // Render generic, non-file symbols once at startup, never during a click.
    func warm() {
        if !glyph.isEmpty {return}
        func store<V:View>(_ key:String,_ view:V) {
            let renderer=ImageRenderer(content:view)
            renderer.scale=2
            if let cg=renderer.cgImage {glyph[key]=NSImage(cgImage:cg,size:NSSize(width:cg.width/2,height:cg.height/2))}
        }
        store("folder",FolderArt())
        store("photo",Image(systemName:"photo.fill").font(.system(size:40)).foregroundStyle(Color.sky))
        for ext in ["PDF","DOCX","TXT","ZIP","XLSX","PPTX","generic"] {
            store(ext,SheetArt(text:ext == "generic" ? "…" : ext).padding(.horizontal,5))
        }
    }
    func icon(_ e:Entry)->NSImage? {
        if e.isFolder {return glyph["folder"]}
        if e.fileType == .image {return glyph["photo"]}
        return glyph[e.typeLabel] ?? glyph["generic"]
    }
}

struct FileBoard:NSViewRepresentable {
    @ObservedObject var model:IslandModel
    func makeNSView(context:Context)->BoardScroll {
        let view=BoardScroll(frame:.zero)
        view.board.connect(model)
        return view
    }
    func updateNSView(_ v:BoardScroll,context:Context) {v.update(model)}
    static func dismantleNSView(_ nsView:BoardScroll,coordinator:()) {nsView.board.detach()}
    func sizeThatFits(_ proposal:ProposedViewSize,nsView:BoardScroll,context:Context)->CGSize? {
        proposal.replacingUnspecifiedDimensions()
    }
}

final class BoardScroll:NSScrollView {
    let board=BoardView(frame:.zero)
    private var resizing=false
    override init(frame:NSRect) {
        super.init(frame:frame)
        borderType = .noBorder
        drawsBackground=false
        scrollerStyle = .overlay
        hasVerticalScroller=true;hasHorizontalScroller=false
        autohidesScrollers=true
        horizontalScrollElasticity = .none
        verticalScrollElasticity = .allowed
        automaticallyAdjustsContentInsets=false
        documentView=board
    }
    required init?(coder:NSCoder) {fatalError("init(coder:) unavailable")}
    override func layout() {super.layout();resizeBoard()}
    private func resizeBoard() {
        guard !resizing,contentSize.width>2,contentSize.height>1 else {return}
        resizing=true;defer {resizing=false}
        let layout=BoardLayout(width:contentSize.width,list:board.list)
        let target=NSSize(width:contentSize.width,height:max(contentSize.height,ceil(layout.height(board.rows.count))))
        if board.frame.size != target {board.setFrameSize(target);board.needsDisplay=true}
    }
    func update(_ model:IslandModel) {
        if board.language != model.language {
            board.language = model.language
            board.setAccessibilityLabel(tr(.board))
            board.needsDisplay = true
        }
        if board.revision != model.revision || board.list != model.list {
            board.load(model)
            resizeBoard()
            if contentView.bounds.origin != .zero {contentView.scroll(to:.zero);reflectScrolledClipView(contentView)}
        }
        if model.keyboardFocus != board.focusID {
            board.focusID=model.keyboardFocus
            if let id=model.keyboardFocus,let i=board.indices[id] {board.scrollToVisible(board.metrics.rect(i))}
        }
    }
}

final class BoardView:NSView {
    private(set) var rows=[Entry]()
    private(set) var indices=[UUID:Int]()
    private(set) var list=false
    private(set) var revision:UInt64 = .max
    var focusID:UUID?
    var language = AppLanguage.english
    private var subscription:AnyCancellable?
    private var modeSubscription:AnyCancellable?
    private var multiple=false
    private var marquee:Marquee?
    private var ids=Set<UUID>()
    private var hovered:Int?
    private var tracking:NSTrackingArea?
    private var clicks=FileClicks()
    private var action:(IslandEvent)->Void={_ in}
    private weak var model:IslandModel?
    private let thumbnails=Thumbnails()
    private var visibleIndices:Range<Int>=0..<0
    private var previewRequest:DispatchWorkItem?
    var metrics:BoardLayout {BoardLayout(width:bounds.width,list:list)}
    override var isFlipped:Bool {true}
    override var isOpaque:Bool {false}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    func connect(_ model:IslandModel) {
        self.model=model;action=model.event
        subscription=model.selected.$ids.sink { [weak self] ids in self?.updateSelection(ids) }
        modeSubscription=model.selected.$multiple.removeDuplicates().sink { [weak self] active in
            guard let self else {return}
            self.multiple=active
            self.clicks.cancel();self.needsDisplay=true
        }
        thumbnails.updated={ [weak self] id in
            guard let self,let i=self.indices[id] else {return}
            self.invalidate(i)
        }
        setAccessibilityElement(true);setAccessibilityRole(.group);setAccessibilityLabel(tr(.board))
    }
    func detach() {
        subscription?.cancel();subscription=nil;modeSubscription?.cancel();modeSubscription=nil;marquee=nil
        thumbnails.discard();previewRequest?.cancel();previewRequest=nil
        clicks.cancel();removeAllToolTips();rows=[];indices=[:];ids=[]
        action={_ in};model=nil
    }
    func load(_ model:IslandModel) {
        clicks.cancel();hovered=nil;marquee=nil
        revision=model.revision;list=model.list
        rows=model.displayed;indices=model.positions
        visibleIndices=0..<0;needsDisplay=true
        if rows.isEmpty {thumbnails.discard()}
    }
    private func updateSelection(_ new:Set<UUID>) {
        let change=ids.symmetricDifference(new)
        ids=new
        for id in change {if let i=indices[id] {invalidate(i)}}
    }
    private func invalidate(_ index:Int) {
        let rect=metrics.rect(index)
        if rect.intersects(visibleRect) {setNeedsDisplay(rect.insetBy(dx:-1,dy:-1))}
    }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking {removeTrackingArea(tracking)}
        let area=NSTrackingArea(rect:.zero,options:[.mouseMoved,.mouseEnteredAndExited,.inVisibleRect,.activeAlways],owner:self,userInfo:nil)
        addTrackingArea(area);tracking=area
    }
    private func pointer(_ event:NSEvent)->NSPoint {
        window?.convertPoint(toScreen:event.locationInWindow) ?? event.locationInWindow
    }
    private func index(_ event:NSEvent)->Int? {metrics.index(convert(event.locationInWindow,from:nil),count:rows.count)}
    private func hoveredIndex(_ i:Int?) {
        guard hovered != i else {return}
        if let hovered {invalidate(hovered)}
        hovered=i
        if let i {invalidate(i)}
    }
    override func mouseMoved(with event:NSEvent) {hoveredIndex(index(event))}
    override func mouseExited(with event:NSEvent) {hoveredIndex(nil)}
    override func mouseDown(with event:NSEvent) {
        guard let model,!model.busy else {return}
        if window?.isKeyWindow==false {window?.makeKey()}
        if model.searchFocused {model.searchFocused=false}
        let local=convert(event.locationInWindow,from:nil)
        guard let i=metrics.index(local,count:rows.count) else {
            clicks.cancel()
            let add=event.modifierFlags.contains(.command) || event.modifierFlags.contains(.shift)
            marquee=Marquee(origin:local,previous:add ? model.selection : [])
            if !add {model.resetSelection()}
            return
        }
        marquee=nil
        if event.modifierFlags.contains(.control) {rightMouseDown(with:event);return}
        let id=rows[i].id,point=pointer(event)
        clicks.begin(id,point:point,clicks:multiple ? 1 : event.clickCount,flags:event.modifierFlags)
        action(.beginDrag(id,point,event.modifierFlags))
    }
    override func mouseDragged(with event:NSEvent) {
        if var drag=marquee {
            _=autoscroll(with:event)
            let old=drag.box
            drag.move(to:convert(event.locationInWindow,from:nil))
            marquee=drag
            model?.selection=drag.ids(rows:rows,layout:metrics)
            setNeedsDisplay(old.union(drag.box).insetBy(dx:-2,dy:-2))
            return
        }
        let point=pointer(event)
        clicks.move(point);action(.moveDrag(point))
    }
    override func mouseUp(with event:NSEvent) {
        if let marquee {
            let dirty=marquee.box.insetBy(dx:-2,dy:-2)
            self.marquee=nil;setNeedsDisplay(dirty);return
        }
        let point=pointer(event)
        let id=clicks.end(index(event).map{rows[$0].id},point:point)
        action(.endDrag(point))
        if let id {
            // Finish the AppKit mouse transaction before handing off to LaunchServices.
            DispatchQueue.main.async { [weak self] in
                guard let self,self.window != nil,self.indices[id] != nil else {return}
                self.action(.open(id))
            }
        }
    }
    override func rightMouseDown(with event:NSEvent) {
        clicks.cancel();marquee=nil
        if let i=index(event) {action(.rightClick(rows[i].id))}
    }

    // The scroll viewport, not selection or tracking changes, controls I/O.
    private func schedulePreviews(_ range:Range<Int>) {
        guard visibleIndices != range else {return}
        visibleIndices=range
        previewRequest?.cancel()
        let work=DispatchWorkItem { [weak self] in
            guard let self,self.window != nil,self.visibleIndices==range,range.upperBound<=self.rows.count else {return}
            let visible=self.rows[range]
            self.thumbnails.keepVisible(Set(visible.map(\.id)))
            for entry in visible {self.thumbnails.request(entry)}
        }
        previewRequest=work
        DispatchQueue.main.asyncAfter(deadline:.now()+0.09,execute:work)
    }
    override func draw(_ dirtyRect:NSRect) {
        let layout=metrics, viewport=visibleRect
        let visible=layout.visible(viewport,count:rows.count)
        schedulePreviews(visible)
        for i in visible {
            let rect=layout.rect(i)
            guard rect.intersects(dirtyRect),needsToDraw(rect) else {continue}
            let entry=rows[i]
            Self.paint(entry,in:rect,list:list,selected:ids.contains(entry.id),hot:hovered==i,thumbnail:thumbnails.cached(entry.id),multiple:multiple)
        }
        if let box=marquee?.box,box.width>2 || box.height>2 {
            let p=NSBezierPath(roundedRect:box,xRadius:3,yRadius:3)
            NSColor.controlAccentColor.withAlphaComponent(0.18).setFill();p.fill()
            NSColor.controlAccentColor.setStroke();p.lineWidth=1;p.stroke()
        }
    }
    // Used by the actual grid and by the offscreen stress test.
    static func paint(_ e:Entry,in r:NSRect,list:Bool,selected:Bool,hot:Bool,thumbnail:CGImage?,multiple:Bool=false) {
        let color=NSColor(calibratedRed:0.12,green:0.52,blue:1,alpha:1)
        if selected || hot {
            let radius:CGFloat=list ? 9:14
            let p=NSBezierPath(roundedRect:r.insetBy(dx:0.5,dy:0.5),xRadius:radius,yRadius:radius)
            (selected ? color.withAlphaComponent(0.28) : NSColor.white.withAlphaComponent(0.075)).setFill();p.fill()
            if selected {NSColor(calibratedRed:0.28,green:0.68,blue:1,alpha:0.9).setStroke();p.lineWidth=1;p.stroke()}
        }
        let center=list ? NSPoint(x:r.minX+27,y:r.midY) : NSPoint(x:r.midX,y:r.minY+40)
        let scale:CGFloat=list ? 0.43 : 1
        if let cg=thumbnail {
            let f=scale*min(74/CGFloat(cg.width),56/CGFloat(cg.height))
            let w=CGFloat(cg.width)*f,h=CGFloat(cg.height)*f
            let dest=NSRect(x:center.x-w/2,y:center.y-h/2,width:w,height:h)
            NSColor.white.withAlphaComponent(0.94).setFill()
            NSBezierPath(roundedRect:dest.insetBy(dx:-2*scale,dy:-2*scale),xRadius:4*scale,yRadius:4*scale).fill()
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect:dest,xRadius:3*scale,yRadius:3*scale).addClip()
            NSImage(cgImage:cg,size:dest.size).draw(in:dest,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
            NSGraphicsContext.restoreGraphicsState()
        } else if let glyph=BoardIcons.shared.icon(e) {
            let w=glyph.size.width*scale,h=glyph.size.height*scale
            let dest=NSRect(x:center.x-w/2,y:center.y-h/2,width:w,height:h)
            glyph.draw(in:dest,from:.zero,operation:.sourceOver,fraction:1,respectFlipped:true,hints:nil)
        }
        // Paint selection above landscape previews, including their white border.
        let c=NSRect(x:r.maxX-22,y:list ? (r.midY-7.5) : (r.minY+6),width:15,height:15)
        if multiple || selected {
            NSColor.black.withAlphaComponent(0.48).setFill()
            NSBezierPath(ovalIn:c.insetBy(dx:-0.75,dy:-0.75)).fill()
        }
        if multiple && !selected {
            NSColor.white.withAlphaComponent(0.63).setStroke()
            let ring=NSBezierPath(ovalIn:c.insetBy(dx:0.6,dy:0.6));ring.lineWidth=1.25;ring.stroke()
        }
        if selected {
            color.setFill();NSBezierPath(ovalIn:c).fill()
            let check=NSBezierPath()
            check.move(to:NSPoint(x:c.minX+4,y:c.minY+7.7));check.line(to:NSPoint(x:c.minX+6.5,y:c.minY+10))
            check.line(to:NSPoint(x:c.minX+11,y:c.minY+4.9))
            NSColor.white.setStroke();check.lineCapStyle = .round;check.lineJoinStyle = .round;check.lineWidth=1.65;check.stroke()
        }
        func label(_ string:String,_ rect:NSRect,size:CGFloat,faint:Bool=false,head:Bool=false) {
            let style=NSMutableParagraphStyle()
            style.alignment=list ? .left : .center
            style.lineBreakMode=head ? .byTruncatingHead : .byTruncatingMiddle
            let font=NSFont.systemFont(ofSize:size,weight:list && !faint ? .medium : .regular)
            (string as NSString).draw(in:rect,withAttributes:[.paragraphStyle:style,.font:font,.foregroundColor:NSColor.white.withAlphaComponent(faint ? 0.6 : 0.94)])
        }
        if list {
            label(e.name,NSRect(x:r.minX+54,y:r.midY-8.5,width:max(24,r.width-293),height:19),size:13)
            label(e.pathLabel,NSRect(x:r.maxX-222,y:r.midY-7.8,width:123,height:17),size:11.5,faint:true,head:true)
            label(e.typeLabel,NSRect(x:r.maxX-87,y:r.midY-7.5,width:60,height:17),size:11.5,faint:true)
        } else {
            // Preserve the extension instead of wrapping just “ng” onto a second line.
            label(e.name,NSRect(x:r.minX+4,y:r.minY+79,width:max(12,r.width-8),height:18),size:12.5)
        }
    }
}

struct Marquee {
    let origin:NSPoint
    let previous:Set<UUID>
    private(set) var point:NSPoint?
    var box:NSRect {
        let to=point ?? origin
        return NSRect(x:min(origin.x,to.x),y:min(origin.y,to.y),width:abs(origin.x-to.x),height:abs(origin.y-to.y))
    }
    mutating func move(to point:NSPoint) {self.point=point}
    func ids(rows:[Entry],layout:BoardLayout)->Set<UUID> {
        guard let point,hypot(point.x-origin.x,point.y-origin.y)>=4 else {return previous}
        let rect=box.insetBy(dx:-0.5,dy:-0.5)
        var ids=previous
        for i in layout.visible(rect,count:rows.count) where layout.rect(i).insetBy(dx:2,dy:2).intersects(rect) {
            ids.insert(rows[i].id)
        }
        return ids
    }
}
