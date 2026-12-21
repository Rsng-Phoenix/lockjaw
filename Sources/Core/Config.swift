import Foundation

/// Every tunable number in one place. Values the owner changes live in Settings
/// (AppSettings); these are the technical limits and timings around them.
enum Config {
    static let bundleID = "io.github.rsng-phoenix.keylock"

    // Auto-lock
    /// Time without real keyboard or trackpad use before KeyLock locks, in seconds.
    static let defaultIdleSeconds = 60
    static let idleSecondsRange = 5...3600
    static let idleCheckSeconds: TimeInterval = 1

    // KeyLock password
    static let minimumPasswordLength = 3
    static let maximumPasswordLength = 64
    /// How many recent key presses are kept in memory while locked (never saved).
    static let typedKeyMemory = 64
    static let saltBytes = 16
    /// PBKDF2 rounds. Checked on every key press, so it must stay a few milliseconds.
    static let hashRounds: UInt32 = 20_000

    // Mac password fallback: pause before the next try, by number of wrong tries so far.
    static let macPasswordWrongPauses: [TimeInterval] = [1, 1, 5, 15, 30]

    // Screen elements
    /// Size of the invisible bottom-right spot that opens the unlock panel.
    static let cornerSpotSize: CGFloat = 60
    static let unlockPanelSeconds: TimeInterval = 45
    /// The unlock ripple: water-drop rings from the centre of each screen past its corners.
    static let unlockAnimationSeconds: TimeInterval = 1.3
    static let unlockRippleRings = 4
    static let unlockRippleGap: TimeInterval = 0.13

    // Surprise: the fake search (Cmd+Space or the Spotlight menu bar icon) and its reveal
    static let defaultSurpriseText = "No Party, Sorry"
    static let surpriseTextMaxLength = 60
    static let surpriseResultsLimit = 6
    static let surpriseRevealSeconds: TimeInterval = 1.8
    /// How long the card keeps throwing confetti: one quick party-popper burst.
    static let surpriseBurstSeconds: TimeInterval = 0.12
    static let surpriseSearchSeconds: TimeInterval = 45
    /// Folders whose apps the fake search lists (names and icons only; nothing is opened),
    /// including sub-folders of your own (e.g. /Applications/Work), down to this many levels.
    static let surpriseAppFolders = ["/Applications", "/System/Applications", "~/Applications"]
    static let surpriseAppFolderDepth = 3
    /// Always listed in the fake search, installed or not, so the bait is there to find.
    /// Skipped when an installed app already carries the name (e.g. "Zoho Mail - Desktop").
    static let surpriseDecoyApps = ["Zoho Mail", "Trident"]
    /// App that owns the Spotlight icon in the menu bar, and how long to wait for macOS
    /// to say what was clicked there.
    static let spotlightBundleID = "com.apple.Spotlight"
    /// Clicks on these while locked also show the surprise: Dock icons and Stage Manager.
    static let dockBundleID = "com.apple.dock"
    static let stageManagerBundleID = "com.apple.WindowManager"
    static let menuBarLookupTimeout: Float = 0.15

    // Keychain item holding the password hash
    static let keychainService = bundleID
    static let keychainAccount = "unlock-password"

    // Testing aid: `--safety-unlock-after <seconds>` unlocks by itself after that time.
    static let safetyUnlockArgument = "--safety-unlock-after"
    static let safetyUnlockRange = 10...3600
    /// Testing aid: `--preview` shows the lock screens once without blocking anything.
    static let previewArgument = "--preview"
}
