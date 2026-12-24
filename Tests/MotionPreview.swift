import AppKit
import ImageIO
import UniformTypeIdentifiers

// Render the same geometric paths and alpha values used by the application
// without recording the user's desktop. This is a timing illustration only.
enum MotionPreview {
    static func save(to url:URL,content:CGImage)throws {
        let bounds=CGSize(width:744,height:488),surface=CGSize(width:656,height:434)
        let start=IslandSilhouette(size:CGSize(width:236,height:46),radius:15)
        let finish=IslandSilhouette(size:surface,radius:26)
        let reveal=Unfold(from:start,to:finish,closing:false)
        let close=Unfold(from:finish,to:start,closing:true)
        let hold=3.0
        let ramp=Int(hold*25)
        let up=Int((reveal.duration*50).rounded()),down=Int((close.duration*50).rounded())
        let n=ramp+up+1+down+1
        guard let writer=CGImageDestinationCreateWithURL(url as CFURL,UTType.gif.identifier as CFString,n,nil) else {throw UserIssue("Cannot create the animation preview")}
        CGImageDestinationSetProperties(writer,[kCGImagePropertyGIFDictionary:[kCGImagePropertyGIFLoopCount:0]] as CFDictionary)
        func frame(_ outline:IslandSilhouette,progress:CGFloat?,opacity:CGFloat,delay:Double)throws {
            guard let g=CGContext(data:nil,width:Int(bounds.width),height:Int(bounds.height),bitsPerComponent:8,bytesPerRow:0,
                              space:CGColorSpaceCreateDeviceRGB(),bitmapInfo:CGImageAlphaInfo.premultipliedLast.rawValue) else {throw UserIssue("Cannot allocate the preview frame buffer")}
            g.setFillColor(red:0.56,green:0.69,blue:0.87,alpha:1)
            g.fill(CGRect(origin:.zero,size:bounds))
            g.setFillColor(red:0.73,green:0.81,blue:0.94,alpha:1);g.fill(CGRect(x:0,y:451,width:744,height:37))
            g.translateBy(x:44,y:54)
            let mask=outline.path(in:surface)
            g.saveGState();g.addPath(mask)
            g.setFillColor(gray:0,alpha:1)
            g.setShadow(offset:CGSize(width:0,height:-3),blur:9,color:CGColor(gray:0,alpha:0.25))
            g.fillPath();g.restoreGState()
            if let p=progress {
                g.setLineCap(.round);g.setLineWidth(2.6)
                for (length,color) in [(128.0,CGColor(gray:0.26,alpha:1)),(128.0*p,CGColor(red:0.42,green:0.82,blue:1,alpha:1))] {
                    g.setStrokeColor(color);g.move(to:CGPoint(x:264,y:393));g.addLine(to:CGPoint(x:264+length,y:393));g.strokePath()
                }
            }
            if opacity>0 {
                g.addPath(mask);g.clip();g.setAlpha(opacity);g.interpolationQuality = .high
                g.draw(content,in:CGRect(origin:.zero,size:surface))
            }
            guard let result=g.makeImage() else {throw UserIssue("Could not render a preview frame")}
            CGImageDestinationAddImage(writer,result,[kCGImagePropertyGIFDictionary:[
                kCGImagePropertyGIFDelayTime:delay,kCGImagePropertyGIFUnclampedDelayTime:delay
            ]] as CFDictionary)
        }
        for i in 0..<ramp {
            try autoreleasepool {try frame(start,progress:min(1,Double(i)/25/NotchPress.fillDuration(hold)),opacity:0,delay:0.04)}
        }
        for i in 0..<up {
            let t=Double(i)/Double(up)
            try autoreleasepool {try frame(reveal.outline(t),progress:nil,opacity:reveal.alpha(t),delay:0.02)}
        }
        try frame(finish,progress:nil,opacity:1,delay:1.6)
        for i in 0..<down {
            let t=Double(i)/Double(down)
            try autoreleasepool {try frame(close.outline(t),progress:nil,opacity:0,delay:0.02)}
        }
        try frame(start,progress:nil,opacity:0,delay:0.55)
        guard CGImageDestinationFinalize(writer),let check=CGImageSourceCreateWithURL(url as CFURL,nil),
            CGImageSourceGetCount(check)==n else {throw UserIssue("Animation frame count mismatch")}
        print("Verified motion preview frames",n)
    }
}
