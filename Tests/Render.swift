import SwiftUI
import AppKit

// Deterministic fixture artwork only. No user directory or pasteboard.
private struct Landscape:View {
    var warm:Bool
    var body:some View {
        let shades = warm ? [Color(red:0.34,green:0.26,blue:0.55),Color(red:1,green:0.52,blue:0.33),Color(red:1,green:0.82,blue:0.55)] : [Color(red:0.06,green:0.47,blue:0.74),Color(red:0.48,green:0.8,blue:0.94),Color(red:0.97,green:0.89,blue:0.79)]
        ZStack {
            LinearGradient(colors:shades,startPoint:.top,endPoint:.bottom)
            Circle().fill(Color(red:1,green:0.94,blue:0.8)).frame(width:19,height:19).offset(x:warm ? 21 : -24,y:-10)
            ForEach(0..<3,id:\.self) { k in
                Path { p in
                    p.move(to:CGPoint(x:0,y:80))
                    for i in 0...120 {
                        let y=38+Double(k)*11+sin(Double(i)*0.073+Double(k)*2.5)*7+sin(Double(i)*0.15+Double(k))*3
                        p.addLine(to:CGPoint(x:Double(i),y:y))
                    }
                    p.addLine(to:CGPoint(x:120,y:80));p.closeSubpath()
                }.fill((warm ? Color(red:0.18,green:0.09,blue:0.28) : Color(red:0.035,green:0.23,blue:0.36)).opacity(Double(k)*0.18+0.44))
            }
        }.frame(width:120,height:80).clipped()
    }
}

private struct Backdrop:View {
    var body:some View {
        ZStack {
            LinearGradient(colors:[.init(red:0.54,green:0.79,blue:0.96),.init(red:0.25,green:0.48,blue:0.82),.init(red:0.34,green:0.32,blue:0.72)],startPoint:.topLeading,endPoint:.bottomTrailing)
            Path {p in
                p.move(to:.init(x:0,y:148));p.addCurve(to:.init(x:750,y:273),control1:.init(x:260,y:0),control2:.init(x:630,y:610))
                p.addLine(to:.init(x:750,y:500));p.addLine(to:.init(x:0,y:500));p.closeSubpath()
            }.fill(LinearGradient(colors:[Color(red:0.26,green:0.39,blue:0.8),Color(red:0.67,green:0.66,blue:0.97)],startPoint:.topLeading,endPoint:.bottomTrailing))
            Path {p in
                p.move(to:.init(x:0,y:371));p.addCurve(to:.init(x:750,y:80),control1:.init(x:140,y:570),control2:.init(x:560,y:374))
                p.addLine(to:.init(x:750,y:510));p.addLine(to:.init(x:0,y:510));p.closeSubpath()
            }.fill(LinearGradient(colors:[Color(red:0.47,green:0.84,blue:1),Color(red:0.2,green:0.49,blue:0.83)],startPoint:.topLeading,endPoint:.bottomTrailing))
            Color.white.opacity(0.18).frame(height:37).frame(maxHeight:.infinity,alignment:.top)
        }.clipped()
    }
}

@main struct FixtureRenderer {
    @MainActor static func board(_ model:IslandModel,_ previews:[UUID:CGImage]) -> CGImage? {
        let layout=BoardLayout(width:604,list:model.list)
        guard let cg=CGContext(data:nil,width:1208,height:576,bitsPerComponent:8,bytesPerRow:0,
                               space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        cg.translateBy(x:0,y:576);cg.scaleBy(x:2,y:-2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current=NSGraphicsContext(cgContext:cg,flipped:true)
        for (index,row) in model.displayed.prefix(model.list ? 6 : 10).enumerated() {
            BoardView.paint(row,in:layout.rect(index),list:model.list,selected:model.selection.contains(row.id),hot:false,thumbnail:previews[row.id],multiple:model.selected.multiple)
        }
        NSGraphicsContext.restoreGraphicsState()
        return cg.makeImage()
    }
    @MainActor static func main() throws {
        BoardIcons.shared.warm()
        let destination = URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
        for selectedLanguage in AppLanguage.allCases {
            try render(selectedLanguage, in: destination.appendingPathComponent(selectedLanguage.rawValue,isDirectory:true))
        }
    }
    @MainActor static func render(_ language: AppLanguage, in folder: URL) throws {
        try FileManager.default.createDirectory(at:folder,withIntermediateDirectories:true)
        Strings.shared.use(language)
        print("Language",language.rawValue)
        let stamp=FileStamp(stat())
        let model=IslandModel()
        model.language=language
        let names=["Trips","Coast.jpg","Notes.pdf","Studio","Dusk.png","Research","Budget.xlsx","Brief.pdf","Minutes.docx","References"]
        let dirs:Set<Int>=[0,3,5,9]
        let entries=names.enumerated().map { i,n in
            Entry(id:UUID(),kind:.incognito,original:"/Example/Documents/"+n,file:stamp,container:stamp,created:Date(timeIntervalSince1970:Double(1000-i)),directory:dirs.contains(i))
        }
        var previews=[UUID:CGImage]()
        for i in [1,4] {
            let r=ImageRenderer(content:Landscape(warm:i==4))
            r.scale=2;previews[entries[i].id]=r.cgImage
        }
        model.items=entries
        let open=AccessSession(enabled:false,save:{_ in})
        open.present()
        let locked=AccessSession(enabled:true,save:{_ in})
        locked.present()
        @discardableResult func save(_ name:String,_ access:AccessSession)throws -> Data {
            let secure=access.phase == .locked
            let content=ZStack(alignment:.top) {
                Backdrop()
                IslandView(model:model,access:access,snapshot:true,boardPreview:secure ? nil : board(model,previews))
                    .frame(width:secure ? 442 : 656,height:secure ? 272 : 434)
                    .shadow(color:.black.opacity(0.25),radius:12,y:7)
            }.frame(width:secure ? 544 : 744,height:secure ? 320 : 488)
            let render=ImageRenderer(content:content)
            render.scale=2
            guard let image=render.cgImage,let data=NSBitmapImageRep(cgImage:image).representation(using:.png,properties:[:]) else {throw UserIssue("Cannot render sample")}
            if !name.isEmpty {
                try data.write(to:folder.appendingPathComponent(name+".png"))
                print("Rendered",name,image.width,image.height)
            }
            return data
        }
        try save("overview",open)
        let guarded = AccessSession(enabled:false,save:{_ in},make:{IllustrationTouch()})
        guarded.present()
        guarded.authenticate(.enable){_ in}
        guard guarded.enabled else {throw UserIssue("Lock fixture failed")}
        try save("unlocked",guarded)
        let preview=ImageRenderer(content:IslandView(model:model,access:open,snapshot:true,boardPreview:board(model,previews)).frame(width:656,height:434))
        preview.scale=2
        if language == .english, let content=preview.cgImage {try MotionPreview.save(to:folder.appendingPathComponent("notch.gif"),content:content)}
        let lockedWithEntries=try save("locked",locked)
        model.toggleMultiple()
        try save("choosing",open)
        model.selection=[entries[0].id,entries[2].id,entries[5].id]
        try save("selection",open)
        model.selectAll()
        try save("all",open)
        model.list=true
        model.selection=[entries[1].id,entries[2].id]
        try save("list",open)
        model.toggleMultiple();model.receiving=true
        try save("drop",open)
        model.receiving=false;model.items=[];model.resetSelection()
        try save("empty",open)
        model.query="Private search example";model.detail="Unseen filename";model.notice="Protected"
        model.selection=[entries[0].id,entries[2].id]
        let lockedWithoutEntries=try save("",locked)
        guard lockedWithoutEntries==lockedWithEntries else {throw UserIssue("Locked panel leaked item state")}
        print("OK Locked views are identical with and without items")
    }
}

private final class IllustrationTouch: FingerprintCheck {
    func begin(_ reason:String, completion:@escaping(Result<Void,Error>)->Void) { completion(.success(())) }
    func cancel() {}
}
