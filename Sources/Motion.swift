import AppKit
import QuartzCore

// Core Animation owns the fill from the first visible frame. The input
// clock and the render server use one timestamp. Reserve the final 100 ms
// for the full bar so the user actually sees the end of the gesture.
final class ProgressBand:NSView {
    private let plate=CAShapeLayer(),track=CAShapeLayer(),fill=CAShapeLayer()
    override init(frame:NSRect) {
        super.init(frame:frame)
        wantsLayer=true
        for shape in [plate,track,fill] {
            shape.fillColor=nil
            layer?.addSublayer(shape)
        }
        plate.fillColor=NSColor.black.cgColor
        for shape in [track,fill] {
            shape.lineCap = .round;shape.lineWidth=2.6
        }
        track.strokeColor=NSColor(white:0.26,alpha:1).cgColor
        fill.strokeColor=NSColor(calibratedRed:0.42,green:0.82,blue:1,alpha:1).cgColor
    }
    required init?(coder:NSCoder) {fatalError("init(coder:) unavailable")}
    func begin(since start:CFTimeInterval,duration:TimeInterval) {
        let w=bounds.width
        let line=CGMutablePath(),span=min(128,w*0.61)
        line.move(to:CGPoint(x:(w-span)/2,y:5));line.addLine(to:CGPoint(x:(w+span)/2,y:5))
        CATransaction.begin();CATransaction.setDisableActions(true)
        for shape in [plate,track,fill] {shape.frame=bounds}
        plate.path=IslandSilhouette(size:bounds.size,radius:15).path(in:bounds.size)
        track.path=line;fill.path=line;fill.strokeEnd=1
        let animation=CABasicAnimation(keyPath:"strokeEnd")
        animation.fromValue=0;animation.toValue=1
        animation.duration=NotchPress.fillDuration(duration)
        animation.beginTime=fill.convertTime(start,from:nil)
        animation.timingFunction=CAMediaTimingFunction(name:.linear)
        fill.add(animation,forKey:"hold")
        CATransaction.commit()
    }
    func finish() {
        CATransaction.begin();CATransaction.setDisableActions(true)
        fill.removeAnimation(forKey:"hold");fill.strokeEnd=1
        CATransaction.commit()
    }
}

// All coordinates are bottom-up AppKit points. The top edge stays pinned
// to the camera. Every outline has identical segments and control points.
struct IslandSilhouette:Equatable {
    var size:CGSize
    var radius:CGFloat
    func path(in canvas:CGSize)->CGPath {
        let top=canvas.height,bottom=top-size.height
        let s=min(12,max(0,size.width/6))
        let x=(canvas.width-size.width)/2, l=x+s, r=canvas.width-x-s
        let b=min(radius,(size.height-s)/2,(r-l)/2)
        let p=CGMutablePath()
        p.move(to:CGPoint(x:x,y:top))
        p.addLine(to:CGPoint(x:r+s,y:top))
        p.addQuadCurve(to:CGPoint(x:r,y:top-s),control:CGPoint(x:r,y:top))
        p.addLine(to:CGPoint(x:r,y:bottom+b))
        p.addCurve(to:CGPoint(x:r-b,y:bottom),control1:CGPoint(x:r,y:bottom+0.42*b),control2:CGPoint(x:r-0.42*b,y:bottom))
        p.addLine(to:CGPoint(x:l+b,y:bottom))
        p.addCurve(to:CGPoint(x:l,y:bottom+b),control1:CGPoint(x:l+0.42*b,y:bottom),control2:CGPoint(x:l,y:bottom+0.42*b))
        p.addLine(to:CGPoint(x:l,y:top-s))
        p.addQuadCurve(to:CGPoint(x:x,y:top),control:CGPoint(x:l,y:top))
        p.closeSubpath()
        return p
    }
}

struct Unfold {
    let from:IslandSilhouette
    let to:IslandSilhouette
    let closing:Bool
    var duration:CFTimeInterval {closing ? 0.285 : (from.size.height>90 ? 0.37 : 0.48)}
    // Damped horizontal spring. The vertical sweep follows a few frames
    // later and slows to a stop without stretching the file contents.
    func outline(_ fraction:Double)->IslandSilhouette {
        if fraction<=0 {return from}
        if fraction>=1 {return to}
        let t=fraction
        func mix(_ x:CGFloat,_ y:CGFloat,_ p:Double)->CGFloat {x+(y-x)*p}
        func ease(_ fraction:Double)->Double {fraction*fraction*fraction*(10+fraction*(-15+6*fraction))}
        let x,y:Double
        if closing {
            x=ease(t);y=1-pow(1-t,3)*(1+3*t)
        } else {
            let d=7.7,w=5.7
            let swing=1-exp(-d*t)*(cos(w*t)+(d/w)*sin(w*t))
            let settle=ease(max(0,(t-0.72)/0.28))
            x=swing*(1-settle)+settle
            let v=max(0,(t-0.047)/0.953)
            y=1-pow(1-v,4.0)*(1+4.0*v)
        }
        return IslandSilhouette(size:CGSize(width:mix(from.size.width,to.size.width,x),
                                              height:mix(from.size.height,to.size.height,y)),
                                radius:mix(from.radius,to.radius,y))
    }
    func alpha(_ t:Double)->Double {
        if closing {return 0}
        let v=max(0,min(1,(t-0.26)/0.68))
        return v*v*(3-2*v)
    }
}

// One stable hosting hierarchy per app. The black shell and its clipping
// mask animate on the compositor, independent of the file grid and timers.
final class MotionStage:NSView {
    private let shell=CAShapeLayer()
    private let cut=CAShapeLayer()
    private let pane=NSView(frame:.zero)
    private var curve:Unfold?
    private var began:CFTimeInterval=0
    private var epoch=UUID()
    override var isFlipped:Bool {false}
    init(content:NSView) {
        super.init(frame:.zero)
        wantsLayer=true;autoresizingMask=[.width,.height]
        shell.fillColor=NSColor.black.cgColor;cut.fillColor=NSColor.black.cgColor
        layer?.addSublayer(shell)
        pane.wantsLayer=true
        pane.autoresizingMask=[.width,.height]
        addSubview(pane)
        pane.addSubview(content)
        content.frame=pane.bounds;content.autoresizingMask=[.width,.height]
    }
    required init?(coder:NSCoder) {fatalError("init(coder:) unavailable")}
    func prime(_ initial:IslandSilhouette) {
        epoch=UUID()
        CATransaction.begin();CATransaction.setDisableActions(true)
        shell.removeAllAnimations();cut.removeAllAnimations()
        pane.layer?.removeAnimation(forKey:"filesIn")
        pane.alphaValue=0
        pane.frame=bounds
        cut.frame=pane.bounds;shell.frame=bounds
        let path=initial.path(in:bounds.size)
        shell.path=path;cut.path=path
        pane.layer?.mask=cut
        CATransaction.commit()
    }
    func current(fallback:IslandSilhouette)->IslandSilhouette {
        if let curve {return curve.outline((CACurrentMediaTime()-began)/curve.duration)}
        return fallback
    }
    func settle(_ final:IslandSilhouette,show:Bool) {
        epoch=UUID();curve=nil
        CATransaction.begin();CATransaction.setDisableActions(true)
        shell.removeAllAnimations();cut.removeAllAnimations()
        pane.layer?.removeAnimation(forKey:"filesIn")
        pane.layer?.mask=nil;pane.alphaValue=show ? 1:0
        shell.frame=bounds;shell.path=final.path(in:bounds.size)
        CATransaction.commit()
    }
    func play(_ transition:Unfold,animated:Bool,completion:@escaping()->Void) {
        let show = !transition.closing
        guard animated,let contentLayer=pane.layer else {
            settle(transition.to,show:show);completion();return
        }
        let token=UUID();epoch=token
        let count=max(24,Int(ceil(transition.duration*120)))
        let fractions=(0...count).map{Double($0)/Double(count)}
        let outlines=fractions.map{transition.outline($0).path(in:bounds.size)}
        let shape=CAKeyframeAnimation(keyPath:"path")
        shape.values=outlines
        shape.duration=transition.duration
        shape.calculationMode = .linear
        shape.fillMode = .backwards
        let fade=CAKeyframeAnimation(keyPath:"opacity")
        fade.values=fractions.map{transition.alpha($0)}
        fade.duration=transition.duration
        fade.fillMode = .backwards
        began=CACurrentMediaTime()+0.008
        curve=transition
        CATransaction.begin();CATransaction.setDisableActions(true)
        // A completion from a previous open, unlock or close cannot tear
        // down a newer panel, even if the gesture was reversed in flight.
        CATransaction.setCompletionBlock { [weak self] in
            DispatchQueue.main.async {
                guard let self,self.epoch==token else {return}
                self.settle(transition.to,show:show);completion()
            }
        }
        shell.frame=bounds;cut.frame=pane.bounds
        shell.path=outlines.last;cut.path=outlines.last
        shape.beginTime=shell.convertTime(began,from:nil)
        shell.add(shape,forKey:"outline")
        pane.alphaValue=show ? 1 : 0
        if show {
            contentLayer.mask=cut
            shape.beginTime=cut.convertTime(began,from:nil)
            cut.add(shape,forKey:"outline")
            fade.beginTime=contentLayer.convertTime(began,from:nil)
            contentLayer.add(fade,forKey:"filesIn")
        } else {
            cut.removeAllAnimations();contentLayer.mask=nil
            contentLayer.removeAnimation(forKey:"filesIn")
        }
        CATransaction.commit()
    }
}
