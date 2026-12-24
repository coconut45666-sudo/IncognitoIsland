import AppKit
import Combine
import QuartzCore
import Foundation

enum InteractionChecks {
    @MainActor static func run()throws {
        var count=0
        func ok(_ flag:Bool,_ note:String)throws {
            guard flag else {throw UserIssue("FAIL "+note)}
            count+=1;print("OK",note)
        }
        func spin(_ seconds:TimeInterval,until ready:()->Bool)->Bool {
            let end=ProcessInfo.processInfo.systemUptime+seconds
            while !ready() && ProcessInfo.processInfo.systemUptime<end {
                RunLoop.current.run(until:Date(timeIntervalSinceNow:0.004))
            }
            return ready()
        }
        let stamp=FileStamp(stat())
        let rows=(0..<61).map { i in
            Entry(id:UUID(),kind:.incognito,original:"/synthetic/图集-\(i)/较长的插画样本-\(i).png",file:stamp,container:stamp,created:Date(timeIntervalSince1970:1000-Double(i)))
        }
        let model=IslandModel()
        model.items=rows
        let board=BoardView(frame:NSRect(x:0,y:0,width:604,height:1800))
        board.connect(model);board.load(model)
        let revision=model.revision
        var rebuilds=0
        let observer=model.objectWillChange.sink {rebuilds+=1}
        let start=CACurrentMediaTime()
        for i in 0..<10_000 {
            model.select(rows[i%61].id,modifiers:[])
            if i%5==4 {model.select(rows[i%61].id,modifiers:[],keepGroup:true)}
        }
        let elapsed=CACurrentMediaTime()-start
        print("10000 selection changes with native board connected",Int(elapsed*1000),"ms")
        try ok(model.revision==revision && rebuilds==0 && model.selection.count==1,"Ten thousand changes avoid sorting or rebuilding the collection")
        try ok(elapsed<2.5,"Rapid selection does not depend on file availability")
        observer.cancel()
        for list in [false,true] {
            let layout=BoardLayout(width:604,list:list)
            var good=true
            for i in rows.indices {
                let rect=layout.rect(i)
                if layout.index(NSPoint(x:rect.midX,y:rect.midY),count:61) != i {good=false}
                if !layout.visible(rect,count:61).contains(i) {good=false}
            }
            try ok(good && layout.height(61)>=layout.rect(60).maxY,"Hit testing matches all 61 item centers after scrolling"+(list ? " · list":" · grid"))
            try ok(layout.index(.zero,count:61)==nil && layout.index(.init(x:605,y:24),count:61)==nil,"Clicking a gap cannot select an adjacent item")
        }
        var clicks=FileClicks()
        let a=rows[0].id,b=rows[1].id
        let point=NSPoint(x:10,y:10)
        clicks.begin(a,point:point,clicks:1,flags:[])
        try ok(clicks.end(a,point:point)==nil,"A single click does not open a file")
        clicks.begin(b,point:point,clicks:2,flags:[])
        try ok(clicks.end(b,point:point)==nil,"Two quick clicks on different photos are independent")
        clicks.begin(a,point:point,clicks:1,flags:[])
        _=clicks.end(a,point:point)
        clicks.begin(a,point:point,clicks:2,flags:[])
        try ok(clicks.end(a,point:point)==a && clicks.end(a,point:point)==nil,"A double-click on one photo opens it once on release")
        clicks.begin(b,point:point,clicks:1,flags:[]);_=clicks.end(b,point:point)
        clicks.begin(b,point:point,clicks:2,flags:[])
        clicks.move(.init(x:120,y:10))
        try ok(clicks.end(b,point:point)==nil,"Dragging during a double-click and returning cannot open a file")
        clicks.begin(b,point:point,clicks:1,flags:[]);_=clicks.end(b,point:point)
        clicks.begin(b,point:point,clicks:2,flags:[.command])
        try ok(clicks.end(b,point:point)==nil,"Modifier selection cannot accidentally open a file")
        board.detach()
        let scroll=BoardScroll(frame:NSRect(x:0,y:0,width:604,height:288))
        var starts=0,ends=0
        var release:IslandModel.Release = .keep
        model.event={event in
            switch event {
            case .beginDrag(let id,_,let flags):starts+=1;release=model.press(id,flags:flags)
            case .endDrag:ends+=1;model.release(release,dragged:false);release = .keep
            default:break
            }
        }
        let native=scroll.board
        native.connect(model)
        scroll.update(model);scroll.layoutSubtreeIfNeeded()
        let originalSize=native.frame.size
        try ok(originalSize.width==604 && originalSize.height>1600 && native.visibleRect.height==288,"NSScrollView reports the correct grid and viewport sizes for 61 items")
        let t=CACurrentMediaTime()
        for i in 0..<500 {
            let r=native.metrics.rect(i%10)
            let point=native.convert(NSPoint(x:r.midX,y:r.midY),to:nil)
            guard let down=NSEvent.mouseEvent(with:.leftMouseDown,location:point,modifierFlags:[],timestamp:Double(i),windowNumber:0,context:nil,eventNumber:i*2,clickCount:(i%2)+1,pressure:1),
                  let up=NSEvent.mouseEvent(with:.leftMouseUp,location:point,modifierFlags:[],timestamp:Double(i)+0.001,windowNumber:0,context:nil,eventNumber:i*2+1,clickCount:(i%2)+1,pressure:0) else {throw UserIssue("Could not create a mouse event")}
            native.mouseDown(with:down);native.mouseUp(with:up)
        }
        print("500 AppKit down/up pairs",Int(1000*(CACurrentMediaTime()-t)),"ms")
        try ok(starts==500 && ends==500 && model.selection==[rows[9].id],"Five hundred AppKit down and up pairs reach the right items")
        model.resetSelection()
        func tap(_ i:Int,_ count:Int=1,_ flags:NSEvent.ModifierFlags=[])throws {
            let rect=native.metrics.rect(i)
            let p=native.convert(NSPoint(x:rect.midX,y:rect.midY),to:nil)
            guard let down=NSEvent.mouseEvent(with:.leftMouseDown,location:p,modifierFlags:flags,timestamp:1000,windowNumber:0,context:nil,eventNumber:1001,clickCount:count,pressure:1),
                  let up=NSEvent.mouseEvent(with:.leftMouseUp,location:p,modifierFlags:flags,timestamp:1000.04,windowNumber:0,context:nil,eventNumber:1002,clickCount:count,pressure:0) else {throw UserIssue("Could not create the test event")}
            native.mouseDown(with:down);native.mouseUp(with:up)
        }
        model.toggleMultiple()
        try tap(0);try tap(1,2);try tap(5)
        try ok(model.selected.multiple && model.selection==[rows[0].id,rows[1].id,rows[5].id],"Three quick clicks in multi-select mode check three separate cells")
        try tap(1)
        try ok(model.selection==[rows[0].id,rows[5].id],"A second click removes only that item")
        let held=model.press(rows[0].id,flags:[])
        let heldIds=model.selection
        model.release(held,dragged:true)
        try ok(model.selection==heldIds && heldIds.contains(rows[0].id),"Dragging keeps the source and the whole selection together")
        model.selectAll()
        try ok(model.selection.count==61 && model.selected.multiple,"Select All includes offscreen results")
        try tap(4)
        try ok(model.selection.count==60 && !model.selection.contains(rows[4].id),"A click after Select All excludes just one item")
        model.toggleMultiple()
        try ok(model.selection.isEmpty && !model.selected.multiple,"Leaving multiple selection restores normal click behavior")
        try tap(2);try tap(3,1,[.command])
        try ok(model.selection==[rows[2].id,rows[3].id],"Normal mode supports Command-click")
        try tap(7,1,[.shift])
        try ok(model.selection.count==5,"Normal mode supports Shift range selection")
        let layout=native.metrics
        var band=Marquee(origin:.zero,previous:[])
        let corner=layout.rect(6)
        band.move(to:NSPoint(x:corner.midX,y:corner.midY))
        let wanted=Set([0,1,5,6].map{rows[$0].id})
        try ok(band.ids(rows:rows,layout:layout)==wanted,"A marquee from empty space selects a two-by-two region")
        var reverseBand=Marquee(origin:.init(x:corner.midX,y:corner.midY),previous:[rows[50].id])
        reverseBand.move(to:.zero)
        try ok(reverseBand.ids(rows:rows,layout:layout)==wanted.union([rows[50].id]),"A reverse additive marquee preserves the previous selection")
        // Feed the actual AppKit mouse handlers, including drags that start
        // in the thin empty margin rather than on a tile.
        func boxSelect(_ from:NSPoint,_ to:NSPoint,_ flags:NSEvent.ModifierFlags=[])throws {
            func input(_ kind:NSEvent.EventType,_ local:NSPoint)throws -> NSEvent {
                guard let event=NSEvent.mouseEvent(with:kind,location:native.convert(local,to:nil),
                        modifierFlags:flags,timestamp:1001,windowNumber:0,context:nil,eventNumber:1005,
                        clickCount:1,pressure:kind == .leftMouseUp ? 0 : 1) else {throw UserIssue("Unable to create a marquee event")}
                return event
            }
            native.mouseDown(with:try input(.leftMouseDown,from))
            native.mouseDragged(with:try input(.leftMouseDragged,to))
            native.mouseUp(with:try input(.leftMouseUp,to))
        }
        model.resetSelection()
        let priorStarts=starts,priorEnds=ends
        try boxSelect(NSPoint(x:6,y:6),NSPoint(x:corner.midX,y:corner.midY))
        try ok(model.selection==wanted && starts==priorStarts && ends==priorEnds,"Mouse events select four items from empty space without starting a restore")
        let lastCell=layout.rect(9)
        try boxSelect(NSPoint(x:602,y:lastCell.maxY+2),NSPoint(x:lastCell.midX,y:lastCell.midY),[.command])
        try ok(model.selection==wanted.union([rows[9].id]),"A reverse Command marquee adds one item")
        model.list=true;scroll.update(model);scroll.layoutSubtreeIfNeeded()
        try ok(model.selection==wanted.union([rows[9].id]),"Switching to list mode preserves the whole selection")
        model.toggleMultiple()
        try tap(0);try tap(3)
        try ok(model.selection==[rows[1].id,rows[3].id,rows[5].id,rows[6].id,rows[9].id],"List selection tracks item identity")
        model.selectAll()
        try ok(model.selection==Set(rows.map(\.id)),"Select All includes offscreen list rows")
        let session=AccessSession(enabled:false,save:{_ in})
        session.present()
        let action=model.press(rows[3].id,flags:[])
        var drag=OutwardDrag(start:.init(x:20,y:30),ids:model.selection,session:session.generation)
        let target=NSPoint(x:120,y:-40)
        drag.move(to:target)
        model.release(action,dragged:drag.dragging)
        let viewBox=NSRect(x:0,y:0,width:656,height:434)
        try ok(drag.shouldRestore(at:target,island:viewBox,access:session) && drag.ids==model.selection && drag.ids.count==61,"Dragging a checked row carries all 61 identifiers")
        session.close()
        try ok(!drag.shouldRestore(at:target,island:viewBox,access:session),"Closing cancels the pending group drag")
        model.toggleMultiple()
        model.resetSelection()
        for i in 0..<30 {
            model.list=(i%2==0)
            scroll.update(model);scroll.layoutSubtreeIfNeeded()
        }
        try ok(native.frame.size==originalSize && native.visibleRect.width==604,"Switching layouts repeatedly keeps the viewport stable")
        native.detach()
        model.event={_ in}

        for wait in NotchPress.choices {
            var press=NotchPress()
            press.begin(at:5,duration:wait)
            var last=0.0,good=true
            for frame in 0..<Int(wait*120) {
                let at=5+Double(frame)/120
                if press.update(inside:true,holding:true,now:at) != .none || press.progress<last {good=false}
                last=press.progress
            }
            try ok(good && last==1 && press.update(inside:true,holding:true,now:5+wait) == .open && press.progress==1,"Progress increases monotonically and fills before expanding "+NotchPress.label(wait))
        }
        let small=IslandSilhouette(size:.init(width:236,height:46),radius:15)
        let locked=IslandSilhouette(size:.init(width:442,height:272),radius:26)
        let full=IslandSilhouette(size:.init(width:656,height:434),radius:26)
        let open=Unfold(from:small,to:full,closing:false)
        let lockOpen=Unfold(from:small,to:locked,closing:false)
        let unlock=Unfold(from:locked,to:full,closing:false)
        let close=Unfold(from:full,to:small,closing:true)
        for run in [open,lockOpen,unlock,close] {
            var valid=run.outline(0)==run.from && run.outline(1)==run.to
            var previous=run.from
            for i in 1...120 {
                let t=Double(i)/120, o=run.outline(t)
                let p=o.path(in:full.size).boundingBoxOfPath
                if abs(p.midX-328)>0.001 || abs(p.maxY-434)>0.001 || p.height<30 || abs(previous.size.width-o.size.width)>30 || abs(previous.size.height-o.size.height)>24 {valid=false}
                previous=o
            }
            try ok(valid,"The outline moves continuously across 120 samples with a fixed top and center "+String(Int(run.from.size.width))+"→"+String(Int(run.to.size.width)))
        }
        let interrupted=open.outline(0.29)
        let reverse=Unfold(from:interrupted,to:small,closing:true)
        try ok(reverse.outline(0)==interrupted && reverse.outline(1)==small && close.alpha(0)==0,"Mid-open dismissal continues from the current outline and clears all visible files")
        try ok(open.alpha(0)==0 && open.alpha(0.2)==0 && open.alpha(0.65)>0.1 && open.alpha(1)==1,"Content fades in after opening starts and stays invisible on the first frame")
        let folder=Entry(id:UUID(),kind:.incognito,original:"/synthetic/文件夹",file:stamp,container:stamp,created:Date(),directory:true)
        model.items=rows+[folder]
        model.filter = .folder
        model.selectAll()
        try ok(model.selection==[folder.id],"Select All under Folders excludes images")
        model.filter = .image
        try ok(model.selection.isEmpty,"Changing filters clears invisible selections")
        model.query="图集-10/"
        model.query="样本-10.png"
        model.selectAll()
        try ok(model.selection==[rows[10].id],"Select All stays within search results")
        model.query="";model.selectAll()
        try ok(model.selection.count==61 && !model.selection.contains(folder.id),"Clearing search keeps the current category")
        model.clearSession()
        try ok(model.selection.isEmpty && !model.selected.multiple,"Closing resets multi-select mode")
        model.items=rows
        let productionIds=model.displayed.map(\.id)
        var signals=[String](),responses=0
        let suspended=DispatchSemaphore(value:0)
        let opener=FileOpening(timeout:0.15,validate:{e in
            if e.id==a {_=suspended.wait(timeout:.now()+2)}
            return e.source
        },launch:{url,_,done in
            DispatchQueue.main.async {signals.append(url.path)}
            done(nil)
        })
        let t0=CACurrentMediaTime()
        let accepted=opener.open(rows[0],reveal:false) { if $0 != nil {responses+=1} }
        let duplicate=opener.open(rows[0],reveal:false) { _ in responses+=10 }
        try ok(accepted && !duplicate && CACurrentMediaTime()-t0<0.10,"Coalesce repeated open requests without blocking input")
        let next=opener.open(rows[1],reveal:false) { _ in responses+=1 }
        model.select(productionIds[4],modifiers:[])
        model.clearSession()
        try ok(next && model.items.isEmpty && spin(1){responses==2} && signals==[rows[1].original],"A stalled file allows new selections, dismissal and other open requests")
        suspended.signal()
        let gate=DispatchSemaphore(value:0)
        let race=FileOpening(timeout:0.5,validate:{e in
            _=gate.wait(timeout:.now()+1)
            return e.source
        },launch:{url,_,done in DispatchQueue.main.async {signals.append(url.path)};done(nil)})
        race.open(rows[0],reveal:false) {_ in responses+=10}
        race.cancelAll();gate.signal()
        _=spin(0.07){false}
        try ok(signals.count==1 && responses==2 && opener.count==0 && race.count==0,"A late validation after timeout or dismissal cannot open the original")
        let tracker=WorkerCount()
        let thumb=Thumbnails { _ in
            tracker.start()
            Thread.sleep(forTimeInterval:0.015)
            tracker.stop()
            return nil
        }
        for item in rows.prefix(12) {thumb.request(item);thumb.request(item)}
        try ok(thumb.inFlight==12,"Thumbnail requests are deduplicated by file")
        try ok(spin(3){thumb.inFlight==0} && tracker.maxCount<=2 && tracker.total==12,"No more than two thumbnails decode concurrently")
        for item in rows.suffix(7) {thumb.request(item)}
        thumb.discard()
        try ok(thumb.inFlight==0,"Dismissal clears pending jobs and cached thumbnails")
        print("Passed",count)
    }
}
private final class WorkerCount {
    private let mutex=NSLock()
    private var running=0
    private(set) var total=0
    private(set) var maxCount=0
    func start() {
        mutex.lock();defer{mutex.unlock()}
        running+=1;total+=1;maxCount=max(maxCount,running)
    }
    func stop() {mutex.lock();running-=1;mutex.unlock()}
}
