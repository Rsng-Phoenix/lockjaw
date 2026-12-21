import Foundation

/// Every tunable number in one place. Values the owner changes live in Settings
/// (AppSettings); these are the technical limits and timings around them.
enum Config {
    static let appName = "Lockjaw"
    static let bundleID = "io.github.rsng-phoenix.lockjaw"
    /// The app's earlier name and ID ("KeyLock"): read once to carry settings and the
    /// password hash over, and to spot an old copy still running.
    static let legacyAppName = "KeyLock"
    static let legacyBundleID = "io.github.rsng-phoenix.keylock"
    /// The app's mark inside its own windows: dark in dark mode, light in light mode.
    static let markResourceDark = "AppMark-dark"
    static let markResourceLight = "AppMark-light"

    // Auto-lock
    /// Time without real keyboard or trackpad use before the app locks, in seconds.
    static let defaultIdleSeconds = 60
    static let idleSecondsRange = 5...3600
    static let idleCheckSeconds: TimeInterval = 1

    // The app password
    static let minimumPasswordLength = 3
    static let maximumPasswordLength = 64
    /// How many recent key presses are kept in memory while locked (never saved).
    static let typedKeyMemory = 64
    static let saltBytes = 16
    /// PBKDF2 rounds. Checked on every key press, so it must stay a few milliseconds.
    static let hashRounds: UInt32 = 20_000

    // Quitting needs the app password; pause after a wrong one.
    static let quitWrongPasswordPause: TimeInterval = 1

    // Mac password fallback: pause before the next try, by number of wrong tries so far.
    static let macPasswordWrongPauses: [TimeInterval] = [1, 1, 5, 15, 30]

    // Screen elements
    /// The small lock shown next to the pointer when a real click is blocked.
    static let clickSignSize: CGFloat = 28
    static let clickSignOffset = CGSize(width: 18, height: -18)
    static let clickSignFadeIn: TimeInterval = 0.08
    static let clickSignHold: TimeInterval = 0.4
    static let clickSignFadeOut: TimeInterval = 0.25
    /// The lock animation: rings closing in from the screen edges to the centre, a pulse
    /// where they meet, then (with the corner lock on) the glow flying to the corner.
    /// The full timeline is worked out from these in LockTimeline.
    static let lockRings = 4
    static let lockRingGap: TimeInterval = 0.1
    static let lockRingTravel: TimeInterval = 0.55
    static let lockPulseOverlap: TimeInterval = 0.08
    static let lockPulseSeconds: TimeInterval = 0.3
    /// The glow flying between the centre and the corner lock (lock: in; unlock: out).
    static let lockFlightSeconds: TimeInterval = 0.4
    static let unlockFlightSeconds: TimeInterval = 0.35
    /// The small glowing lock in the top-right corner while locked.
    static let cornerLockSize: CGFloat = 22
    static let cornerLockMargin: CGFloat = 10
    static let cornerLockGlowSeconds: TimeInterval = 2.4
    static let cornerLockFadeIn: TimeInterval = 0.15
    /// With "Reduce motion" on, lock and unlock become a short fade.
    static let reducedMotionSeconds: TimeInterval = 0.35
    /// Size of the invisible bottom-right spot that opens the unlock panel.
    static let cornerSpotSize: CGFloat = 60
    static let unlockPanelSeconds: TimeInterval = 45
    /// After the power / Touch ID button or a click starts Touch ID while locked, how long
    /// it keeps listening for a finger before it stops (the next press starts it again).
    static let touchIDListenSeconds: TimeInterval = 30
    /// macOS process that draws the Touch ID window; clicks may reach it while it is open
    /// (its Cancel and "Use Mac Password…" buttons). Checked on macOS 27.
    static let touchIDWindowOwner = "coreautha"
    static let touchIDFallbackTitle = "Use Mac Password…"
    /// The unlock ripple: water-drop rings from the centre of each screen past its corners.
    static let unlockAnimationSeconds: TimeInterval = 1.3
    static let unlockRippleRings = 4
    static let unlockRippleGap: TimeInterval = 0.13
    /// Extra time an animation window stays after its last layer ends, then it is removed.
    static let overlayRemovalPad: TimeInterval = 0.2
    // Animation look (points): drop, pulse and flying glow sizes, and how far past the
    // screen's corners the rings reach.
    static let dropRadius: CGFloat = 14
    static let pulseRadius: CGFloat = 16
    static let flightDotRadius: CGFloat = 12
    static let ringCoverPadding: CGFloat = 60
    /// The liquid-glass band: how wide it is, and how much brighter the glass edge is.
    static let glassBandWidth: CGFloat = 120
    static let glassEdgeWidth: CGFloat = 2
    /// The faint rainbow fringe at the band's edges (points apart), like light in glass.
    static let glassFringeOffset: CGFloat = 2.5
    static let glassOuterEdgeAlpha: CGFloat = 0.75
    static let glassInnerEdgeAlpha: CGFloat = 0.45
    static let glassFringeAlpha: CGFloat = 0.35
    /// Parts of the unlock ripple's length: the drop's splash, and the faint sheen.
    static let unlockSplashShare: Double = 0.3
    static let unlockSheenShare: Double = 0.8
    /// `--preview`: pause between the elements it shows.
    static let previewStepSeconds: TimeInterval = 2.5
    /// Auto-lock waits while Apple's Touch ID / password panel is open, but no longer than
    /// this; then it locks anyway and closes the panel.
    static let ownerCheckMaxSeconds: TimeInterval = 120
    /// "Pause Auto-Lock" in the menu: the ready-made lengths, and the longest custom one.
    static let pauseChoicesMinutes = [5, 10, 30, 60]
    static let pauseMaxMinutes = 24 * 60
    /// The Settings window: its width, and its tallest height. On a shorter screen it is
    /// made to fit, with this much room left; the settings scroll inside it.
    static let settingsWindowWidth: CGFloat = 480
    static let settingsWindowMaxHeight: CGFloat = 640
    static let settingsWindowScreenMargin: CGFloat = 80
    /// The "How to use" and "Check for Updates" windows (the guide also fits short screens).
    static let infoWindowWidth: CGFloat = 460
    static let howToWindowHeight: CGFloat = 600
    /// How often the Settings window re-checks the macOS permissions.
    static let settingsRefreshSeconds: TimeInterval = 2

    // Surprise: the fake search (Cmd+Space or the Spotlight menu bar icon) and its reveal
    static let defaultSurpriseText = "This Mac is locked"
    static let surpriseTextMaxLength = 60
    static let surpriseResultsLimit = 6
    /// Names the owner can add to the fake search that aren't installed: how many, how long.
    static let surpriseExtraNamesLimit = 20
    static let surpriseExtraNameMaxLength = 40
    static let surpriseRevealSeconds: TimeInterval = 1.8
    /// The card's "no" shake, like the macOS login box after a wrong password.
    static let surpriseShakeSeconds: TimeInterval = 0.45
    static let surpriseShakeDistance: CGFloat = 14
    static let surpriseShakeDelay: TimeInterval = 0.12
    static let surpriseSearchSeconds: TimeInterval = 45
    /// Folders whose apps the fake search lists (names and icons only; nothing is opened),
    /// including sub-folders of your own (e.g. /Applications/Work), down to this many levels.
    static let surpriseAppFolders = ["/Applications", "/System/Applications", "~/Applications"]
    static let surpriseAppFolderDepth = 3
    /// Posted by macOS when its own lock screen appears and goes away. Only a hint: the
    /// real state is read from the session, and re-read this often while it is up.
    static let systemScreenLockedNotification = "com.apple.screenIsLocked"
    static let systemScreenUnlockedNotification = "com.apple.screenIsUnlocked"
    static let systemLockRecheckSeconds: TimeInterval = 1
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
    /// Where updates come from: the menu opens this page in the browser (the app itself
    /// never connects), and copies the install command, which also updates.
    static let latestReleaseURL = "https://github.com/Rsng-Phoenix/lockjaw/releases/latest"
    static let installCommand =
        "curl -fsSL https://raw.githubusercontent.com/Rsng-Phoenix/lockjaw/main/install.sh | bash"
    /// Where the password hash is kept: a private file (only the owner's account can read
    /// it) in ~/Library/Application Support/<appName>/. Earlier builds used the Keychain,
    /// which asked again after every update; that item is read once to move it here.
    static let passwordFileName = "password.json"

    // Testing aid: `--safety-unlock-after <seconds>` unlocks by itself after that time.
    static let safetyUnlockArgument = "--safety-unlock-after"
    static let safetyUnlockRange = 10...3600
    /// Testing aid: `--preview` shows the lock screens once without blocking anything.
    static let previewArgument = "--preview"
}
