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
    /// While locked: follow the Mac's sleep settings, keep the Mac awake, or the Mac and display.
    static let lockedAwakeMode = "lockedAwakeMode"
    /// The while-locked display choice kept while "Keep the Mac awake while locked" is off.
    static let lockedAwakeModeWhenOn = "lockedAwakeModeWhenOn"
    /// Keep Awake (menu) options: let the display sleep; stop on low battery.
    static let keepAwakeAllowDisplaySleep = "keepAwakeAllowDisplaySleep"
    static let keepAwakeStopOnLowBattery = "keepAwakeStopOnLowBattery"
    static let keepAwakeLowBatteryPercent = "keepAwakeLowBatteryPercent"
    /// Lid & Heat switches (all lid ones start off; the heat ones start on).
    static let lidAwakeOnCharger = "lidAwakeOnCharger"
    static let lidAwakeOnBattery = "lidAwakeOnBattery"
    static let lidDimScreen = "lidDimScreen"
    static let heatSlowDown = "heatSlowDown"
    static let heatSleep = "heatSleep"
    static let heatSleepOnCharger = "heatSleepOnCharger"
    /// Set while Lockjaw has lid-close sleep off / Low Power Mode on (with the source it was
    /// set for: "c" or "b") / the screen dimmed (old brightness and display), so a crash is
    /// undone at the next start.
    static let sleepDisabledByLockjaw = "sleepDisabledByLockjaw"
    static let lowPowerSourceByLockjaw = "lowPowerSourceByLockjaw"
    static let dimmedBrightness = "dimmedBrightness"
    static let dimmedDisplay = "dimmedDisplay"
    /// Lockjaw quit for an update with the lid shut and the sleep it owed skipped: the new
    /// version sleeps the Mac once it has opened (if the lid is still shut and it isn't docked).
    static let sleepOwedAfterUpdate = "sleepOwedAfterUpdate"
    /// The version a Restart to Update is installing, checked at the next start.
    static let updateExpectedVersion = "updateExpectedVersion"
    /// Privacy: cover the screen while locked, and black instead of blur.
    static let coverWhileLocked = "coverWhileLocked"
    static let coverBlack = "coverBlack"
    static let coverText = "coverText"
    static let lockAnimation = "lockAnimation"
    static let iconAnimation = "iconAnimation"
    static let blackoutDelaySeconds = "blackoutDelaySeconds"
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
