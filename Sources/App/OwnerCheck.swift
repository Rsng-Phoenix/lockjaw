import Foundation
import LocalAuthentication
import OpenDirectory

/// Touch ID while locked. Uses fingerprint only (no Apple password box), because the
/// lock blocks clicks and keys outside KeyLock's own windows; the Mac password is
/// typed into KeyLock's unlock panel instead (MacPassword below).
final class TouchIDUnlock {
    private var context: LAContext?

    var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    func start(onSuccess: @escaping () -> Void) {
        cancel()
        let newContext = LAContext()
        newContext.localizedFallbackTitle = ""
        newContext.localizedCancelTitle = "Close"
        var error: NSError?
        guard newContext.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                           error: &error) else {
            log.notice("touchid.unavailable code=\(error?.code ?? 0, privacy: .public)")
            return
        }
        context = newContext
        newContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                  localizedReason: "unlock the keyboard") { [weak self] ok, error in
            DispatchQueue.main.async {
                guard let self, self.context === newContext else { return }
                self.context = nil
                if ok {
                    onSuccess()
                } else {
                    log.notice("touchid.ended code=\((error as NSError?)?.code ?? 0, privacy: .public)")
                }
            }
        }
    }

    func cancel() {
        context?.invalidate()
        context = nil
    }
}

/// Checks the Mac login password through macOS's own user directory.
/// Only called when the owner presses Return in the unlock panel, never per key,
/// so wrong guesses cannot pile up as failed logins.
enum MacPassword {
    enum Result {
        case correct
        case wrong
        case couldNotCheck
    }

    static func verify(_ password: String, completion: @escaping (Result) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let result: Result
            do {
                let node = try ODNode(session: ODSession.default(),
                                      type: ODNodeType(kODNodeTypeLocalNodes))
                let record = try node.record(withRecordType: kODRecordTypeUsers,
                                             name: NSUserName(), attributes: nil)
                do {
                    try record.verifyPassword(password)
                    result = .correct
                } catch {
                    result = .wrong
                }
            } catch {
                log.error("macpassword.lookup.failed code=\((error as NSError).code, privacy: .public)")
                result = .couldNotCheck
            }
            DispatchQueue.main.async { completion(result) }
        }
    }
}

/// Settings changes (setting or resetting the KeyLock password) need the owner:
/// Touch ID or the Mac password, in Apple's own panel. Only used while unlocked.
enum OwnerCheck {
    static func confirm(reason: String, completion: @escaping (Bool) -> Void) {
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            log.error("ownercheck.unavailable code=\(error?.code ?? 0, privacy: .public)")
            completion(false)
            return
        }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async { completion(ok) }
        }
    }
}
