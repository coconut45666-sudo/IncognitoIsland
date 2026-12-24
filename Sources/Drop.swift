import AppKit

enum FileInput {
    static let legacy=NSPasteboard.PasteboardType("NSFilenamesPboardType")
    static let types:[NSPasteboard.PasteboardType]=[.fileURL,legacy]
    static func read(_ pasteboard:NSPasteboard)->[URL] {
        let modern=pasteboard.readObjects(forClasses:[NSURL.self],options:[.urlReadingFileURLsOnly:true]) as? [URL] ?? []
        if !modern.isEmpty {return modern.filter{$0.isFileURL}}
        let fallback=pasteboard.propertyList(forType:legacy) as? [String] ?? []
        return fallback.filter{$0.hasPrefix("/")}.map{URL(fileURLWithPath:$0)}
    }
    static func operation(_ mask:NSDragOperation)->NSDragOperation {
        // Finder must never delete the source after a drop. Only this host
        // performs the verified, reversible exchange.
        if mask.contains(.generic) {return .generic}
        if mask.contains(.copy) {return .copy}
        if mask.contains(.link) {return .link}
        return []
    }
}

// Used by both the island and its status item. A locked target does not
// even read filenames from the drop, or save it for processing on unlock.
final class FolderDropTarget:NSView {
    var click:(()->Void)?
    var context:(()->Void)?
    var moved:((NSPoint)->Void)?
    var released:((NSPoint)->Void)?
    var notch=false
    var entered:(()->Void)?
    var hover:((Bool)->Void)?
    var receive:(([URL],UUID)->Bool)?
    var accessToken:(()->UUID?)?
    var statusItem=false
    private(set) var hovering=false {didSet {needsDisplay=true;hover?(hovering)}}
    private var accepted:NSDragOperation=[]
    private var session:UUID?
    override init(frame:NSRect) {
        super.init(frame:frame)
        autoresizingMask=[.width,.height]
        registerForDraggedTypes(FileInput.types)
        setAccessibilityElement(false)
    }
    required init?(coder:NSCoder) {fatalError("init(coder:) unavailable")}
    override func acceptsFirstMouse(for event:NSEvent?)->Bool {true}
    override func mouseDown(with event:NSEvent) {
        if event.modifierFlags.contains(.control) {context?()} else {click?()}
    }
    override func mouseDragged(with event:NSEvent) {moved?(NSEvent.mouseLocation)}
    override func mouseUp(with event:NSEvent) {released?(NSEvent.mouseLocation)}
    override func rightMouseDown(with event:NSEvent) {context?()}
    override func draw(_ rect:NSRect) {
        if notch {
            // A nearly clear backing keeps WindowServer hit testing alive on
            // the camera region, without covering menu extras to either side.
            NSColor.black.withAlphaComponent(0.012).setFill()
            bounds.fill()
        }
        if hovering && statusItem {
            NSColor.controlAccentColor.withAlphaComponent(0.32).setFill()
            NSBezierPath(roundedRect:bounds.insetBy(dx:1,dy:1),xRadius:5,yRadius:5).fill()
        }
    }
    func resetDrop() {
        accepted=[];session=nil
        if hovering {hovering=false}
    }
    override func draggingEntered(_ sender:NSDraggingInfo)->NSDragOperation {
        resetDrop()
        entered?()
        guard let token=accessToken?() else {return []}
        let files=FileInput.read(sender.draggingPasteboard)
        let count=files.filter{SelectionFilter.accepts($0)}.count
        accepted=(files.count<=500 && count>0) ? FileInput.operation(sender.draggingSourceOperationMask) : []
        if !accepted.isEmpty {
            session=token;sender.numberOfValidItemsForDrop=count;hovering=true
        }
        return accepted
    }
    override func draggingUpdated(_ sender:NSDraggingInfo)->NSDragOperation {
        guard let session,session==accessToken?() else {resetDrop();return []}
        return accepted
    }
    override func draggingExited(_ sender:NSDraggingInfo?) {resetDrop()}
    override func prepareForDragOperation(_ sender:NSDraggingInfo)->Bool {
        guard let session,session==accessToken?() else {return false}
        return !accepted.isEmpty
    }
    override func performDragOperation(_ sender:NSDraggingInfo)->Bool {
        defer {resetDrop()}
        guard let session,session==accessToken?(), !accepted.isEmpty else {return false}
        let files=FileInput.read(sender.draggingPasteboard)
        guard files.count<=500,files.contains(where:{SelectionFilter.accepts($0)}) else {return false}
        return receive?(files,session)==true
    }
    override func draggingEnded(_ sender:NSDraggingInfo) {resetDrop()}
}
