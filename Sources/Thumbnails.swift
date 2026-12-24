import Foundation
import CoreGraphics

// A shared worker limit applies even if the panel is closed and reopened
// while a slow provider is servicing a previous request. Results and cache
// belong to a single board, and are discarded on close.
final class Thumbnails {
    private static let jobs:OperationQueue = {
        let q=OperationQueue()
        q.name="local.guilan.island.thumbnails"
        q.maxConcurrentOperationCount=2
        q.qualityOfService = .utility
        return q
    }()
    private var generation=UUID()
    private var pending=[UUID:BlockOperation]()
    private var failed=Set<UUID>()
    private let cache=NSCache<NSUUID,CGImage>()
    private let loader:(Entry)->CGImage?
    var updated:((UUID)->Void)?
    var inFlight:Int {pending.count}
    init(loader:@escaping (Entry)->CGImage?=LocalThumbnail.make) {
        self.loader=loader
        cache.countLimit=80
        cache.totalCostLimit=12*1024*1024
    }
    deinit {for work in pending.values {work.cancel()}}
    func cached(_ id:UUID)->CGImage? {cache.object(forKey:id as NSUUID)}
    func request(_ item:Entry) {
        let id=item.id
        guard item.fileType == .image,pending[id]==nil,!failed.contains(id),cached(id)==nil else {return}
        let task=BlockOperation(),token=generation
        pending[id]=task
        task.addExecutionBlock { [weak self,weak task,loader] in
            guard let task,!task.isCancelled else {return}
            let bitmap=autoreleasepool {loader(item)}
            guard !task.isCancelled else {return}
            DispatchQueue.main.async { [weak self] in
                guard let self,self.generation==token,!task.isCancelled,self.pending[id]===task else {return}
                self.pending[id]=nil
                if let bitmap {
                    self.cache.setObject(bitmap,forKey:id as NSUUID,cost:bitmap.height*bitmap.bytesPerRow)
                    self.updated?(id)
                } else {self.failed.insert(id)}
            }
        }
        Self.jobs.addOperation(task)
    }
    func keepVisible(_ ids:Set<UUID>) {
        for id in Array(pending.keys) where !ids.contains(id) {
            pending.removeValue(forKey:id)?.cancel()
        }
    }
    func discard() {
        generation=UUID()
        for operation in pending.values {operation.cancel()}
        pending.removeAll();failed.removeAll();cache.removeAllObjects()
    }
}
