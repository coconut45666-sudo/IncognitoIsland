import Foundation
import LocalAuthentication
import Combine

enum TouchFailure:LocalizedError {
    case cancelled
    var errorDescription:String? {tr(.authCancelled)}
}

protocol FingerprintCheck: AnyObject {
    func begin(_ reason:String, completion:@escaping (Result<Void,Error>)->Void)
    func cancel()
}

final class TouchCheck: FingerprintCheck {
    private let context = LAContext()
    func begin(_ reason:String,completion:@escaping(Result<Void,Error>)->Void) {
        context.localizedCancelTitle=tr(.cancel)
        context.localizedFallbackTitle=""
        context.touchIDAuthenticationAllowableReuseDuration=0
        var error:NSError?
        let policy=LAPolicy.deviceOwnerAuthenticationWithBiometrics
        guard context.canEvaluatePolicy(policy,error:&error),context.biometryType == .touchID else {
            completion(.failure(Self.feedback(error)));return
        }
        context.evaluatePolicy(policy,localizedReason:reason) { success,error in
            DispatchQueue.main.async {
                completion(success ? .success(()) : .failure(Self.feedback(error)))
            }
        }
    }
    private static func feedback(_ error:Error?)->Error {
        switch (error as? LAError)?.code {
        case .userCancel, .systemCancel, .appCancel, .userFallback: return TouchFailure.cancelled
        case .biometryLockout: return UserIssue(tr(.authBlocked))
        case .biometryNotEnrolled: return UserIssue(tr(.authEnroll))
        case .authenticationFailed: return UserIssue(tr(.authFailed))
        default: return UserIssue(tr(.authUnavailable))
        }
    }
    func cancel() {context.invalidate()}
    deinit {context.invalidate()}
}

// All transitions happen on the main thread. Never carry authorization or a
// successful callback over a collapse, including a collapse during evaluation.
final class AccessSession: ObservableObject {
    enum Phase:Equatable { case closed, locked, open }
    enum Intent:Equatable { case enable, disable, unlock }
    @Published private(set) var enabled:Bool
    @Published private(set) var phase:Phase = .closed
    @Published private(set) var evaluating:Intent?
    @Published private(set) var message:String?
    private(set) var cancelled=false
    private(set) var generation=UUID()
    private let save:(Bool)->Void
    private let make:()->FingerprintCheck
    private var check: FingerprintCheck?
    private var request=UUID()
    init(enabled:Bool, save:@escaping(Bool)->Void, make:@escaping()->FingerprintCheck={TouchCheck()}) {
        self.enabled=enabled;self.save=save;self.make=make
    }
    var unlocked:Bool {phase == .open}
    var permitsAction:Bool {unlocked && evaluating == nil}
    func permits(_ token:UUID)->Bool {generation==token && permitsAction}
    func present() {
        guard phase == .closed else {return}
        generation=UUID();message=nil;cancelled=false
        phase=enabled ? .locked : .open
    }
    func close() {
        generation=UUID();request=UUID()
        phase = .closed
        let old=check;check=nil;evaluating=nil;message=nil
        old?.cancel()
    }
    func authenticate(_ goal:Intent, then:@escaping(Bool)->Void) {
        guard evaluating==nil,phase != .closed else {return}
        let reason:String
        switch goal {
        case .unlock:
            guard phase == .locked,enabled else {return}
            reason=tr(.unlockReason)
        case .enable:
            guard unlocked,!enabled else {return}
            reason=tr(.lockScope)
        case .disable:
            guard unlocked,enabled else {return}
            // The explicit disable confirmation is reached only within the
            // existing verified session. No second biometric prompt here.
            enabled=false;save(false);message=nil;then(true);return
        }
        let token=UUID(), session=generation
        let evaluator=make()
        request=token;check=evaluator;evaluating=goal;message=nil;cancelled=false
        evaluator.begin(reason) { [weak self] result in
            guard let self, self.generation==session, self.request==token, self.evaluating==goal else {return}
            self.request=UUID()
            self.check=nil;self.evaluating=nil
            switch result {
            case .failure(let error):
                self.cancelled = error is TouchFailure
                self.message=error.localizedDescription
                then(false)
            case .success:
                switch goal {
                case .unlock:self.phase = .open
                case .enable:self.enabled=true;self.save(true)
                case .disable:return
                }
                self.message=nil
                then(true)
            }
        }
    }
}
