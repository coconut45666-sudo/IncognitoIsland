import AppKit

// A slow file provider or LaunchServices call never owns the UI thread or
// the queue used for journal updates. Relocking cancels any pending handoff.
final class FileOpening {
    typealias Lookup=(Entry)throws->URL
    typealias Handoff=(URL,Bool,@escaping(Error?)->Void)->Void
    private let workers:OperationQueue
    private let validate:Lookup
    private let launch:Handoff
    private let timeout:TimeInterval
    private var pending=[UUID:BlockOperation]()
    var count:Int {pending.count}
    init(timeout:TimeInterval=8,validate:@escaping Lookup={try NativePair($0.source).checkedURL($0)},
         launch:@escaping Handoff=FileOpening.handoff) {
        workers=OperationQueue();workers.name="local.guilan.island.open"
        workers.maxConcurrentOperationCount=2;workers.qualityOfService = .userInitiated
        self.validate=validate;self.launch=launch;self.timeout=timeout
    }
    private static func handoff(_ url:URL,_ reveal:Bool,_ done:@escaping(Error?)->Void) {
        if reveal {NSWorkspace.shared.activateFileViewerSelecting([url]);done(nil)}
        else {
            let config=NSWorkspace.OpenConfiguration()
            config.addsToRecentItems=false
            NSWorkspace.shared.open(url,configuration:config) { _,error in done(error) }
        }
    }
    func cancelAll() {
        let current=pending
        pending.removeAll()
        current.values.forEach{$0.cancel()}
    }
    @discardableResult func open(_ item:Entry,reveal:Bool,complete:@escaping(Error?)->Void)->Bool {
        let id=item.id
        guard pending[id]==nil,pending.count<4 else {return false}
        let task=BlockOperation()
        pending[id]=task
        let finish:(Error?)->Void = { [weak self,weak task] error in
            DispatchQueue.main.async { [weak self,weak task] in
                guard let self,let task,self.pending[id]===task else {return}
                self.pending[id]=nil
                complete(error)
            }
        }
        task.addExecutionBlock { [weak task,validate,launch] in
            guard let task,!task.isCancelled else {return}
            do {
                let target=try validate(item)
                guard !task.isCancelled else {return}
                launch(target,reveal,finish)
            } catch {finish(error)}
        }
        workers.addOperation(task)
        DispatchQueue.main.asyncAfter(deadline:.now()+timeout) { [weak self,weak task] in
            guard let self,let task,self.pending[id]===task else {return}
            self.pending[id]=nil;task.cancel()
            complete(UserIssue(tr(.timeout)))
        }
        return true
    }
}
