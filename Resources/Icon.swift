import Foundation
import CoreGraphics
import ImageIO
let output=URL(fileURLWithPath:CommandLine.arguments[1],isDirectory:true)
let cs=CGColorSpace(name:CGColorSpace.sRGB)!
func color(_ hex:Int,_ alpha:CGFloat = 1) -> CGColor {
    CGColor(colorSpace:cs,components:[CGFloat((hex>>16)&255)/255,CGFloat((hex>>8)&255)/255,CGFloat(hex&255)/255,alpha])!
}
func render(_ size:Int,_ path:String){
    let ctx=CGContext(data:nil,width:size,height:size,bitsPerComponent:8,bytesPerRow:size*4,space:cs,bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x:CGFloat(size)/1024,y:CGFloat(size)/1024)
    func round(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat,_ r:CGFloat)->CGPath {
        CGPath(roundedRect:CGRect(x:x,y:y,width:w,height:h),cornerWidth:r,cornerHeight:r,transform:nil)
    }
    func grad(_ path:CGPath,_ a:CGColor,_ b:CGColor,_ from:CGPoint,_ to:CGPoint){
        ctx.saveGState();ctx.addPath(path);ctx.clip()
        let g=CGGradient(colorsSpace:cs,colors:[a,b] as CFArray,locations:[0,1])!
        ctx.drawLinearGradient(g,start:from,end:to,options:[.drawsAfterEndLocation,.drawsBeforeStartLocation])
        ctx.restoreGState()
    }
    func shade(_ path:CGPath,_ c:CGColor,_ shift:CGFloat,_ blur:CGFloat){
        ctx.saveGState();ctx.setShadow(offset:CGSize(width:0,height:shift),blur:blur,color:c)
        ctx.setFillColor(c);ctx.addPath(path);ctx.fillPath();ctx.restoreGState()
    }
    let frame=round(83,83,858,858,195)
    shade(frame,color(0x163262,0.33),-13,23)
    grad(frame,color(0x63d8ff),color(0x1450c6),CGPoint(x:194,y:937),CGPoint(x:822,y:101))
    ctx.saveGState();ctx.addPath(frame);ctx.clip()
    let sky = CGGradient(colorsSpace:cs,colors:[color(0x1058cf,0.56),color(0x1764dc,0)] as CFArray,locations:[0,1])!
    ctx.drawRadialGradient(sky,startCenter:CGPoint(x:70,y:0),startRadius:0,endCenter:CGPoint(x:120,y:130),endRadius:750,options:[])
    ctx.restoreGState()
    ctx.addPath(frame);ctx.setStrokeColor(color(0xffffff,0.30));ctx.setLineWidth(4);ctx.strokePath()
    let back=CGMutablePath()
    back.move(to:CGPoint(x:186,y:368))
    back.addLine(to:CGPoint(x:186,y:686));back.addQuadCurve(to:CGPoint(x:248,y:748),control:CGPoint(x:186,y:748))
    back.addLine(to:CGPoint(x:392,y:748));back.addCurve(to:CGPoint(x:499,y:681),control1:CGPoint(x:445,y:748),control2:CGPoint(x:462,y:681))
    back.addLine(to:CGPoint(x:770,y:681));back.addQuadCurve(to:CGPoint(x:832,y:619),control:CGPoint(x:832,y:681))
    back.addLine(to:CGPoint(x:832,y:368));back.closeSubpath()
    shade(back,color(0x002261,0.25),-12,20)
    grad(back,color(0xf3ffff),color(0x70d5ff),CGPoint(x:325,y:745),CGPoint(x:325,y:458))
    let page=round(215,285,594,357,36)
    grad(page,color(0x1884e3),color(0x034db3),CGPoint(x:400,y:639),CGPoint(x:400,y:392))
    let front=round(169,247,684,357,61)
    shade(front,color(0x01286a,0.36),-20,33)
    grad(front,color(0xffffff),color(0xc6ecff),CGPoint(x:412,y:592),CGPoint(x:450,y:234))
    let face = CGPath(ellipseIn:CGRect(x:478,y:172,width:375,height:375),transform:nil)
    shade(face,color(0x024798,0.32),-12,23)
    grad(face,color(0x25b5e8),color(0x1558d5),CGPoint(x:519,y:515),CGPoint(x:763,y:210))
    ctx.setLineWidth(26);ctx.addPath(face);ctx.setStrokeColor(color(0xffffff));ctx.strokePath()
    ctx.setLineCap(.round);ctx.setLineJoin(.round);ctx.setLineWidth(30)
    ctx.move(to:CGPoint(x:665,y:464));ctx.addLine(to:CGPoint(x:665,y:355));ctx.addLine(to:CGPoint(x:740,y:309));ctx.strokePath()
    if size>=32{
        ctx.setStrokeColor(color(0x178acb,0.66)); ctx.setLineWidth(24)
        for (y,end) in [(488,420),(428,385)]{ctx.move(to:CGPoint(x:272,y:y));ctx.addLine(to:CGPoint(x:end,y:y));ctx.strokePath()}
    }
    let target=output.appendingPathComponent(path)
    let dest = CGImageDestinationCreateWithURL(target as CFURL,"public.png" as CFString,1,nil)!
    CGImageDestinationAddImage(dest,ctx.makeImage()!,nil)
    precondition(CGImageDestinationFinalize(dest))
}
for base in [16,32,128,256,512] {
    render(base,"icon_\(base)x\(base).png")
    render(base*2,"icon_\(base)x\(base)@2x.png")
}
func chunk(_ name:String,_ payload:Data)->Data {
    var bytes=Data(name.utf8)
    var length=UInt32(payload.count+8).bigEndian
    withUnsafeBytes(of:&length){bytes.append(contentsOf:$0)}
    bytes.append(payload)
    return bytes
}
var body = Data()
for (code,sz,retina) in [("icp4",16,false),("ic11",16,true),("icp5",32,false),("ic12",32,true),("ic07",128,false),("ic13",128,true),("ic08",256,false),("ic14",256,true),("ic09",512,false),("ic10",512,true)] {
    let filename="icon_\(sz)x\(sz)"+(retina ? "@2x" : "")+".png"
    let data=try Data(contentsOf:output.appendingPathComponent(filename))
    body.append(chunk(code,data))
}
try chunk("icns",body).write(to:URL(fileURLWithPath:CommandLine.arguments[2]),options:.atomic)
