import SwiftUI

enum ContentKind: String, CaseIterable {
    case all, folder, image, pdf, other
    var label: String {
        switch self {
        case .all: return tr(.all)
        case .folder: return tr(.folders)
        case .image: return tr(.images)
        case .pdf: return tr(.pdf)
        case .other: return tr(.other)
        }
    }
}
enum ViewOrder: String, CaseIterable {
    case added, name, kind
    var label: String {
        switch self {
        case .added: return tr(.byDate)
        case .name: return tr(.byName)
        case .kind: return tr(.byType)
        }
    }
    static func stored(_ value: String?) -> Self {
        if let value, let current = Self(rawValue: value) {return current}
        switch value {
        case "名称": return .name
        case "类型": return .kind
        default: return .added
        }
    }
}

// The journal contains all information needed for drawing and filtering. Do
// not stat an original path, consult a file provider, or query LaunchServices
// to lay out a cell. The list of image suffixes controls thumbnails only.
extension Entry {
    private static let imageSuffixes=Set("apng png jpeg jpg jpe jfif gif webp heic heif avif tiff tif psd bmp jp2 jxl icns ico dng nef arw raf cr2 cr3 raw orf rw2 exr hdr heics heifs tga pict jpf".split(separator:" ").map(String.init))
    var name:String {(original as NSString).lastPathComponent}
    var fileType:ContentKind {
        if isFolder {return .folder}
        let ext=(original as NSString).pathExtension.lowercased()
        if ext=="pdf" {return .pdf}
        return Self.imageSuffixes.contains(ext) ? .image : .other
    }
    var pathLabel:String {
        let path=(original as NSString).deletingLastPathComponent
        let home=NSHomeDirectory()
        if path==home {return "~"}
        if path.hasPrefix(home+"/") {return "~"+String(path.dropFirst(home.count))}
        return path
    }
    var typeLabel:String {
        if isFolder {return tr(.folder)}
        let ext=(original as NSString).pathExtension.uppercased()
        return ext.isEmpty ? tr(.file) : String(ext.prefix(7))
    }
}

enum IslandEvent {
    case collapse,unlock,changeLock,pick,settings,languages,reveal(UUID),open(UUID),restore(Set<UUID>)
    case rightClick(UUID), beginDrag(UUID,NSPoint,NSEvent.ModifierFlags),moveDrag(NSPoint),endDrag(NSPoint)
    case interaction,clearNotice,details,toggleMultiple,selectAll,clearSelection
}

// Selection has its own publisher. A click invalidates the old and new tiles
// plus the footer, without rebuilding the window or the list.
final class SelectionModel:ObservableObject {
    @Published private(set) var ids=Set<UUID>()
    @Published var multiple=false
    func set(_ value:Set<UUID>) {if ids != value {ids=value}}
}

final class IslandModel:ObservableObject {
    @Published var language = AppLanguage.english
    @Published var items:[Entry]=[] {didSet {reindex()}}
    let selected=SelectionModel()
    var selection:Set<UUID> {get {selected.ids} set {selected.set(newValue)}}
    @Published var query="" {didSet {if oldValue != query {resetSelection();reindex()}}}
    @Published var filter:ContentKind = .all {didSet {if oldValue != filter {resetSelection();reindex()}}}
    @Published var order:ViewOrder = .added {didSet {if oldValue != order {reindex()}}}
    @Published var list=false
    @Published var busy=false
    @Published var receiving=false
    @Published var departing=false
    @Published var outside=false
    @Published var searchFocused=false
    @Published var requestFind=0
    @Published var keyboardFocus:UUID?
    @Published var notice:String?
    @Published var detail:String?
    @Published var header:CGFloat=46
    @Published var cameraGap:CGFloat=0
    @Published var loading=false
    var event:(IslandEvent)->Void={_ in}
    private var anchor:UUID?
    private(set) var displayed=[Entry]()
    private(set) var positions=[UUID:Int]()
    private(set) var revision:UInt64=0
    private func reindex() {
        let term=query.trimmingCharacters(in:.whitespacesAndNewlines)
        var results=items
        if filter != .all {results=results.filter{$0.fileType == filter}}
        if !term.isEmpty {results=results.filter{$0.name.localizedStandardContains(term) || $0.pathLabel.localizedStandardContains(term)}}
        results.sort { a,b in
            switch order {
            case .added: if a.created != b.created {return a.created>b.created}
            case .kind: if a.fileType != b.fileType {
                if a.isFolder || b.isFolder {return a.isFolder}
                return a.fileType.rawValue < b.fileType.rawValue
            }
            case .name:break
            }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
        displayed=results
        positions=Dictionary(results.enumerated().map{($0.element.id,$0.offset)},uniquingKeysWith:{first,_ in first})
        if !selection.isEmpty {selection=selection.intersection(positions.keys)}
        revision &+= 1
    }
    func resetSelection() {selection=[];anchor=nil;if keyboardFocus != nil {keyboardFocus=nil}}
    func toggleMultiple() {
        selected.multiple.toggle()
        if !selected.multiple {resetSelection()}
    }
    func selectAll() {
        guard !displayed.isEmpty else {return}
        if !selected.multiple {selected.multiple=true}
        selection=Set(positions.keys)
        anchor=displayed.first?.id
    }
    enum Release:Equatable {case keep, single(UUID), subtract(UUID)}
    // A selected tile is still a possible drag source. Toggle it only after
    // the button is released in place, never at the start of the drag.
    func press(_ id:UUID,flags:NSEvent.ModifierFlags)->Release {
        guard positions[id] != nil else {return .keep}
        let additive=selected.multiple || flags.contains(.command)
        if flags.contains(.shift) {
            select(id,modifiers:flags)
        } else if selection.contains(id) {
            return additive ? .subtract(id) : .single(id)
        } else {
            select(id,modifiers:additive ? [.command] : [])
        }
        return .keep
    }
    func release(_ decision:Release,dragged:Bool) {
        guard !dragged else {return}
        switch decision {
        case .keep:break
        case .single(let id):select(id,modifiers:[])
        case .subtract(let id):
            if selection.contains(id) {select(id,modifiers:[.command])}
        }
    }
    func clearSession() {
        if selected.multiple {selected.multiple=false}
        items=[];resetSelection();query="";filter = .all;notice=nil;detail=nil
        receiving=false;departing=false;outside=false;searchFocused=false;loading=false
    }
    func select(_ id:UUID,modifiers:NSEvent.ModifierFlags,keepGroup:Bool=false) {
        guard let index=positions[id] else {return}
        if modifiers.contains(.shift),let anchor,let first=positions[anchor] {
            let range=Set(displayed[min(first,index)...max(first,index)].map(\.id))
            selection=modifiers.contains(.command) ? selection.union(range) : range
        } else if modifiers.contains(.command) {
            var ids=selection
            if ids.contains(id) {ids.remove(id)} else {ids.insert(id)}
            selection=ids;anchor=id
        } else if !keepGroup || !selection.contains(id) {
            selection=[id];anchor=id
        }
    }
    func navigate(_ delta:Int,extend:Bool) {
        guard !displayed.isEmpty else {return}
        let current=keyboardFocus ?? anchor
        let i=current.flatMap{positions[$0]}.map{max(0,min(displayed.count-1,$0+delta))} ?? 0
        let id=displayed[i].id
        select(id,modifiers:extend ? [.shift] : [])
        keyboardFocus=id
    }
}

// AppKit's clickCount belongs to a window, not a particular file. A fast
// sequence over adjacent cells must never accidentally launch the second file.
struct FileClicks {
    private var previous:UUID?
    private var pressed:UUID?
    private var origin=NSPoint.zero
    private var possibleDouble=false
    mutating func begin(_ id:UUID,point:NSPoint,clicks:Int,flags:NSEvent.ModifierFlags) {
        possibleDouble=previous==id && clicks==2 && flags.intersection([.command,.control,.option,.shift]).isEmpty
        pressed=id;origin=point;previous=nil
    }
    mutating func move(_ point:NSPoint) {
        if hypot(origin.x-point.x,origin.y-point.y)>=5 {pressed=nil;possibleDouble=false}
    }
    mutating func end(_ id:UUID?,point:NSPoint)->UUID? {
        move(point)
        defer {pressed=nil;possibleDouble=false}
        guard let id,pressed==id else {previous=nil;return nil}
        if possibleDouble {previous=nil;return id}
        previous=id;return nil
    }
    mutating func cancel() {self=FileClicks()}
}
