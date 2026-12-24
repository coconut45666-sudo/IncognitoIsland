import SwiftUI
import ImageIO
import Darwin

extension Color {
    static let sky=Color(red:0.29,green:0.71,blue:1)
    static let ink=Color(red:0.065,green:0.066,blue:0.075)
    static let soft=Color.white.opacity(0.61)
}

// A concave radius on the two shoulders makes the edge flow out of the
// camera cutout. The center of the hardware cutout is always solid black.
struct NotchShape:Shape {
    var shoulder:CGFloat=12
    var bottom:CGFloat=26
    func path(in r:CGRect)->Path {
        let s=shoulder, b=min(bottom,(r.height-s)/2),w=r.width,h=r.height
        var p=Path()
        p.move(to:CGPoint(x:0,y:0))
        p.addLine(to:CGPoint(x:w,y:0))
        p.addQuadCurve(to:CGPoint(x:w-s,y:s),control:CGPoint(x:w-s,y:0))
        p.addLine(to:CGPoint(x:w-s,y:h-b))
        p.addCurve(to:CGPoint(x:w-s-b,y:h),control1:CGPoint(x:w-s,y:h-b*0.42),control2:CGPoint(x:w-s-b*0.42,y:h))
        p.addLine(to:CGPoint(x:s+b,y:h))
        p.addCurve(to:CGPoint(x:s,y:h-b),control1:CGPoint(x:s+b*0.42,y:h),control2:CGPoint(x:s,y:h-b*0.42))
        p.addLine(to:CGPoint(x:s,y:s))
        p.addQuadCurve(to:CGPoint(x:0,y:0),control:CGPoint(x:s,y:0))
        p.closeSubpath()
        return p
    }
}

struct LibraryMark:View {
    var body:some View {
        Image(systemName:"square.stack.3d.up.fill")
            .font(.system(size:18,weight:.medium))
            .foregroundStyle(LinearGradient(colors:[.white,Color(red:0.52,green:0.84,blue:1),.sky],startPoint:.topLeading,endPoint:.bottomTrailing))
    }
}

private struct FolderBack:Shape {
    func path(in r:CGRect)->Path {
        var p=Path()
        p.move(to:.init(x:0,y:42));p.addLine(to:.init(x:0,y:6))
        p.addQuadCurve(to:.init(x:6,y:0),control:.zero)
        p.addLine(to:.init(x:21,y:0))
        p.addCurve(to:.init(x:32,y:5),control1:.init(x:26,y:0),control2:.init(x:26,y:5))
        p.addLine(to:.init(x:58,y:5))
        p.addQuadCurve(to:.init(x:64,y:11),control:.init(x:64,y:5))
        p.addLine(to:.init(x:64,y:42));p.closeSubpath()
        return p
    }
}
struct FolderArt:View {
    var body:some View {
        ZStack(alignment:.top) {
            FolderBack().fill(LinearGradient(colors:[Color(red:0.39,green:0.83,blue:1),Color(red:0.08,green:0.50,blue:0.88)],startPoint:.top,endPoint:.bottom))
            RoundedRectangle(cornerRadius:3.8,style:.continuous)
                .fill(.white.opacity(0.97)).frame(width:57,height:32).offset(y:9)
            RoundedRectangle(cornerRadius:5,style:.continuous)
                .fill(LinearGradient(colors:[Color(red:0.48,green:0.86,blue:1),Color(red:0.22,green:0.69,blue:0.96),Color(red:0.17,green:0.59,blue:0.92)],startPoint:.top,endPoint:.bottom))
                .overlay(RoundedRectangle(cornerRadius:5,style:.continuous).strokeBorder(LinearGradient(colors:[.white.opacity(0.7),.white.opacity(0.04)],startPoint:.top,endPoint:.bottom),lineWidth:0.8))
                .frame(height:40).offset(y:11).shadow(color:.black.opacity(0.14),radius:1,y:-0.5)
        }.frame(width:64,height:51,alignment:.top)
    }
}

private struct SheetShape:Shape {
    func path(in r:CGRect)->Path {
        var p=Path()
        p.move(to:.init(x:4,y:0));p.addLine(to:.init(x:31,y:0))
        p.addLine(to:.init(x:44,y:13));p.addLine(to:.init(x:44,y:53))
        p.addQuadCurve(to:.init(x:40,y:57),control:.init(x:44,y:57))
        p.addLine(to:.init(x:4,y:57));p.addQuadCurve(to:.init(x:0,y:53),control:.init(x:0,y:57))
        p.addLine(to:.init(x:0,y:4));p.addQuadCurve(to:.init(x:4,y:0),control:.zero);p.closeSubpath()
        return p
    }
}
struct SheetArt:View {
    let text:String
    private var color:Color {
        switch text {
        case "PDF":return Color(red:0.96,green:0.25,blue:0.25)
        case "PPT","PPTX","KEY":return .orange
        case "CSV","XLS","XLSX":return .green
        case "ZIP","RAR","7Z":return Color(red:0.74,green:0.55,blue:0.25)
        default:return Color(red:0.13,green:0.49,blue:0.95)
        }
    }
    var body:some View {
        ZStack(alignment:.topLeading) {
            SheetShape().fill(LinearGradient(colors:[.white,Color(white:0.87)],startPoint:.topLeading,endPoint:.bottomTrailing))
            Path {p in
                p.move(to:.init(x:31,y:0));p.addLine(to:.init(x:44,y:13))
                p.addLine(to:.init(x:34,y:13));p.addQuadCurve(to:.init(x:31,y:10),control:.init(x:31,y:13));p.closeSubpath()
            }.fill(Color(white:0.81)).shadow(color:.black.opacity(0.18),radius:0.7,y:0.8)
            VStack(alignment:.leading,spacing:3.3) {
                Capsule().fill(color.opacity(0.78)).frame(width:17,height:2.5)
                ForEach(0..<4,id:\.self){i in Capsule().fill(Color(white:0.73)).frame(width:i==3 ? 19 : 29,height:1.5)}
            }.offset(x:7,y:12)
            Text(text).font(.system(size:10.2,weight:.bold,design:.rounded)).minimumScaleFactor(0.7)
                .foregroundStyle(.white).lineLimit(1).padding(.horizontal,4.2)
                .frame(minWidth:33,maxWidth:45,minHeight:16)
                .background(color.gradient,in:RoundedRectangle(cornerRadius:4,style:.continuous))
                .fixedSize(horizontal:true,vertical:false).offset(x:-3,y:36)
        }.frame(width:44,height:57)
    }
}

enum LocalThumbnail {
    // No Quick Look cache or external preview service. Only visible, local
    // image entries are decoded after the panel has been authorized.
    static func make(_ item:Entry) -> CGImage? {
        guard item.fileType == .image else {return nil}
        var f=stat()
        let url=item.protected
        guard lstat(url.path,&f)==0,NativePair.matches(f,item),f.st_size>0,f.st_size<=100_000_000,
              f.st_flags & UInt32(SF_DATALESS)==0, f.st_blocks>0 else {return nil}
        guard let source=CGImageSourceCreateWithURL(url as CFURL,[kCGImageSourceShouldCache:false] as CFDictionary) else {return nil}
        let opts:[CFString:Any]=[kCGImageSourceCreateThumbnailFromImageAlways:true,
                                  kCGImageSourceThumbnailMaxPixelSize:180,
                                  kCGImageSourceCreateThumbnailWithTransform:true,
                                  kCGImageSourceShouldCacheImmediately:true]
        // Decompress into a tiny private bitmap on this worker. Drawing the
        // returned image must never fault in the user file on the main thread.
        guard let thumb=CGImageSourceCreateThumbnailAtIndex(source,0,opts as CFDictionary),
              thumb.width>0,thumb.height>0,thumb.width<=256,thumb.height<=256,
              let bitmap=CGContext(data:nil,width:thumb.width,height:thumb.height,bitsPerComponent:8,
                  bytesPerRow:0,space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {return nil}
        bitmap.draw(thumb,in:CGRect(x:0,y:0,width:thumb.width,height:thumb.height))
        return bitmap.makeImage()
    }
}
