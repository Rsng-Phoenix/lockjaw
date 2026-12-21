import CoreGraphics
import Foundation
import LocalAuthentication
import OpenDirectory

/// Touch ID while locked. Uses fingerprint only (no Apple password box), because the
/// lock blocks clicks and keys outside Lockjaw's own windows; the Mac password is
/// typed into Lockjaw's unlock panel instead (MacPassword below).
final class TouchIDUnlock {
    private var context: LAContext?

    var isListening: Bool { context != nil }

    var isAvailable: Bool {
        LAContext().canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
    }

    /// onFallback: the owner chose "Use Mac Password…" in macOS's Touch ID window.
    func start(onSuccess: @escaping () -> Void, onFallback: @escaping () -> Void) {
        cancel()
        let newContext = LAContext()
        newContext.localizedFallbackTitle = Config.touchIDFallbackTitle
        newContext.localizedCancelTitle = "Close"
        var error: NSError?
        guard newContext.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                           error: &error) else {
            log.notice("touchid.unavailable code=\(error?.code ?? 0, privacy: .public)")
            return
        }
        context = newContext
        log.notice("touchid.started")
        newContext.evaluatePolicy(.deviceOwnerAuthenticationWithBiometrics,
                                  localizedReason: "unlock the keyboard") { [weak self] ok, error in
            DispatchQueue.main.async {
                log.notice("touchid.answer ok=\(ok, privacy: .public) code=\((error as NSError?)?.code ?? 0, privacy: .public)")
                guard let self, self.context === newContext else { return }
                self.context = nil
                if ok {
                    onSuccess()
                } else if (error as? LAError)?.code == .userFallback {
                    onFallback()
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

    /// Where macOS's Touch ID window is on screen (Quartz coordinates), while listening.
    /// Reads only window positions and owners, never their content.
    var windowRects: [CGRect] {
        guard isListening,
              let windows = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements],
                                                       kCGNullWindowID) as? [[String: Any]]
        else { return [] }
        return windows.compactMap { window in
            guard window[kCGWindowOwnerName as String] as? String == Config.touchIDWindowOwner,
                  let bounds = window[kCGWindowBounds as String] as? NSDictionary
            else { return nil }
            return CGRect(dictionaryRepresentation: bounds)
        }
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

/// Settings changes (setting or resetting the Lockjaw password) need the owner:
/// Touch ID or the Mac password, in Apple's own panel. Only used while unlocked.
enum OwnerCheck {
    /// The panel now on screen, if any (main thread only).
    /// Which window asked: closing a window closes only the panel that window opened.
    enum Asker { case settings, quit }

    private static var current: LAContext?
    private static var currentAsker: Asker?
    private static var startedAt = Date.distantPast

    /// True while the panel is open, for up to Config.ownerCheckMaxSeconds.
    static var holdsAutoLock: Bool {
        current != nil && Date().timeIntervalSince(startedAt) < Config.ownerCheckMaxSeconds
    }

    static func confirm(reason: String, for asker: Asker, completion: @escaping (Bool) -> Void) {
        cancel()
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else {
            log.error("ownercheck.unavailable code=\(error?.code ?? 0, privacy: .public)")
            completion(false)
            return
        }
        current = context
        currentAsker = asker
        startedAt = Date()
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: reason) { ok, _ in
            DispatchQueue.main.async {
                // Cancelled (the Mac locked meanwhile): the answer no longer counts.
                guard current === context else { return }
                current = nil
                currentAsker = nil
                completion(ok)
            }
        }
    }

    /// Closes Apple's panel without approving anything: any panel (asker nil, used when
    /// locking), or only the one that window opened.
    static func cancel(for asker: Asker? = nil) {
        guard current != nil, asker == nil || asker == currentAsker else { return }
        current?.invalidate()
        current = nil
        currentAsker = nil
    }
}
