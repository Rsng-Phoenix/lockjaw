import Foundation

/// The names settings are saved under (one home: used by AppSettings and the migration).
enum SettingsKeys {
    static let autoLock = "autoLock"
    static let idleSeconds = "idleSeconds"
    /// Older builds stored the wait in minutes; read once to carry the choice over.
    static let legacyIdleMinutes = "idleMinutes"
    static let mouseMovementCounts = "mouseMovementCounts"
    static let showClickSign = "showClickSign"
    static let showCornerLock = "showCornerLock"
    static let surpriseEnabled = "surpriseEnabled"
    static let surpriseText = "surpriseText"
    /// The fake search shows only the apps the owner picked (otherwise every installed app).
    static let surpriseOnlyChosen = "surpriseOnlyChosen"
    static let surpriseChosenApps = "surpriseChosenApps"
    /// Names the owner added that aren't installed (shown with a plain app icon).
    static let surpriseExtraNames = "surpriseExtraNames"
    /// The "How to use" window has been shown once (it opens by itself on first start).
    static let howToShown = "howToShown"
    /// Set when the owner declined to let the app read the old password hash.
    static let legacyPasswordDeclined = "legacyPasswordDeclined"
    /// Set once the hash is in the password file, so the Keychain is never read again.
    static let passwordMovedToFile = "passwordMovedToFile"

    /// Everything the earlier "KeyLock" app could have saved.
    static let carriedOver = [autoLock, idleSeconds, legacyIdleMinutes, surpriseEnabled, surpriseText]
}

/// Keychain errors that mean the owner said no to sharing the old password hash.
/// Other errors (keychain locked, a damaged item) are retried on the next start.
enum KeychainRefusal {
    static let authFailed: Int32 = -25293   // errSecAuthFailed
    static let userCanceled: Int32 = -128   // errSecUserCanceled

    static func isOwnerRefusal(_ status: Int32) -> Bool {
        status == authFailed || status == userCanceled
    }
}

/// What to do with the old app's password hash on start.
enum PasswordMigration {
    enum OldItem: Equatable { case found, missing, refused(Int32) }
    enum Step: Equatable { case nothing, copy, retryLater, markDeclined }

    /// Reading the old item may show a Keychain prompt, so it is read only when needed.
    static func shouldReadOld(declined: Bool, newItemExists: Bool) -> Bool {
        !declined && !newItemExists
    }

    static func step(old: OldItem) -> Step {
        switch old {
        case .found: return .copy
        case .missing: return .nothing
        case .refused(let status):
            return KeychainRefusal.isOwnerRefusal(status) ? .markDeclined : .retryLater
        }
    }
}

enum SettingsMigration {
    /// The old app's saved values that the new app should copy: only keys the old app
    /// really saved (pass its persistent domain, not registered defaults) and only where
    /// the new app has not saved its own value yet. Running it again copies nothing.
    static func valuesToCopy(old: [String: Any], new: [String: Any]) -> [String: Any] {
        var copy: [String: Any] = [:]
        for key in SettingsKeys.carriedOver where new[key] == nil {
            if let value = old[key] { copy[key] = value }
        }
        return copy
    }
}
