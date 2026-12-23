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
    /// Keep Awake (menu): ready-made lengths, the longest custom length, and the battery
    /// level below which a session stops (when its "stop on low battery" option is on).
    static let keepAwakeMinuteChoices = [5, 10, 15, 30, 45]
    static let keepAwakeHourChoices = [1, 2, 3, 4, 6, 8, 12]
    /// "While a file is downloading" ends once the file stops changing for this long.
    static let keepAwakeDownloadQuietSeconds: TimeInterval = 120
    /// How often the downloading file's size is read, and how many files of a package
    /// (Safari's .download) are counted at most.
    static let keepAwakeDownloadCheckSeconds: TimeInterval = 5
    static let keepAwakeDownloadMaxFiles = 200
    /// A Keep Awake or Pause dialog left open closes by itself (as Cancel) after this long, so
    /// it can't hold off auto-lock.
    static let dialogTimeoutSeconds: TimeInterval = 120
    /// The number box in the Pause and Keep Awake dialogs.
    static let dialogFieldWidth: CGFloat = 120
    static let dialogFieldHeight: CGFloat = 24
    /// App icons in the "While an App Runs" menu, in points.
    static let menuAppIconSize: CGFloat = 16
    /// The most pmset steps LidKeeper.restoreAll can run on quit, counted: (1) the one already
    /// running (its wait plus a second kill wait, as a straggler), (2) sleep back on, (3) Low
    /// Power Mode and (4) sleep now inside it, (5) Low Power Mode again; a waiting or owed
    /// sleep now takes the place of (3)–(4), as it sends at most one. Five, plus one spare.
    static let lidRestoreSteps = 6
    /// The longest putting lid settings back can take on quit: each step up to lidCommandTimeout
    /// plus lidCommandKillWaitSeconds.
    static let lidRestoreWorstSeconds: TimeInterval = TimeInterval(lidRestoreSteps) * (lidCommandTimeout + lidCommandKillWaitSeconds)
        + lidStragglerAllowanceSeconds
    /// Extra time on quit for earlier commands that were stopped but hadn't ended (each is
    /// given lidCommandKillWaitSeconds more; a few at most).
    static let lidStragglerAllowanceSeconds: TimeInterval = 3 * lidCommandKillWaitSeconds
    /// After kill/Ctrl+C, how long putting lid settings back may take before the app just ends.
    static let quitSignalGraceSeconds: TimeInterval = lidRestoreWorstSeconds + 2
    /// "Until a Time…" opens set to this far ahead.
    static let keepAwakeUntilTimeDefaultSeconds: TimeInterval = 60 * 60
    static let keepAwakeMaxMinutes = 24 * 60
    static let keepAwakeLowBatteryPercent = 20
    static let defaultKeepAwakeStopOnLowBattery = true
    /// Off by default: the screen-dark switch (lid-closed mode) and the privacy cover.
    static let defaultLidDimScreen = false
    static let defaultCoverWhileLocked = false
    static let defaultCoverBlack = false
    /// Off: Keep Awake keeps the display on too.
    static let defaultKeepAwakeAllowDisplaySleep = false
    /// Black cover: seconds without real input before the built-in screen turns fully off
    /// (0 = never), the choices in Settings, and how often it's checked while locked.
    static let defaultBlackoutDelaySeconds = 5
    static let blackoutDelayChoices = [0, 5, 10, 30, 60]
    /// How late the repeating checks may fire, as a share of their interval (lets macOS batch
    /// wake-ups while a Mac sits locked for hours).
    static let timerToleranceFraction = 0.5
    /// While the blackout has it dark: how often it checks nothing raised the brightness.
    static let blackoutKeepDarkSeconds: TimeInterval = 1
    static let blackoutCheckSeconds: TimeInterval = 0.2
    static let blackoutBrightness: Float = 0
    /// A brightness this close to the dark level still counts as dark (a crash leftover is then
    /// put back; above it, the owner has set a brightness since).
    static let darkBrightnessMargin: Float = 0.02
    /// The most displays read when looking for the built-in one or an external one.
    static let maxDisplays = 16
    static let keepAwakeLowBatteryChoices = [10, 20, 30, 50]
    /// While locked, the Mac follows its own sleep settings unless the owner picks otherwise.
    static let defaultLockedAwakeMode = LockedAwakeMode.followMac
    /// What "Keep the Mac awake while locked" turns on the first time: the display stays on too.
    static let defaultLockedAwakeOnMode = LockedAwakeMode.displayOn
    /// The name macOS shows for Lockjaw's "stay awake" request (`pmset -g assertions`).
    static let keepAwakeReason = "\(appName): keeping this Mac awake"
    /// Lid-closed mode: the one system rule (sudoers) that lets Lockjaw switch lid-close
    /// sleep and Low Power Mode without asking for the admin password each time.
    /// One file per macOS account: /etc/sudoers.d/lockjaw-<account number>.
    static let sudoersFolder = "/etc/sudoers.d"
    static let sudoersFilePrefix = "lockjaw-"
    /// The one shared rule file an early test build used; removed whenever the rule changes.
    static let legacySudoersFile = "/etc/sudoers.d/lockjaw"
    /// With "slow down when hot", how long Low Power Mode gets to cool a "serious" Mac before
    /// it is put to sleep anyway.
    static let heatSlowDownSeconds: TimeInterval = 5 * 60
    /// How long the Mac must stay below "serious" before it counts as cooled down (Low Power
    /// Mode off again, lid-closed mode allowed again after a heat sleep).
    static let heatCoolDownSeconds: TimeInterval = 3 * 60
    /// After a pmset command fails, how long before Lockjaw tries it again.
    static let lidRetrySeconds: TimeInterval = 60
    /// The longest one pmset command may take before it's given up on.
    static let lidCommandTimeout: TimeInterval = 10
    /// After a timed-out pmset is stopped, how long to wait for it to really end: until then its
    /// change may still land, so Lockjaw can't yet tell what is set.
    static let lidCommandKillWaitSeconds: TimeInterval = 2
    /// How many times a failed "sleep now" (lid shut, lid-close sleep back on) is tried.
    static let lidSleepNowTries = 10
    /// While pmset runs: how often a quit's wait checks it, and the run-loop slice the app keeps
    /// turning in meanwhile (so the lock and timers keep working).
    static let lidCommandPollMicroseconds: useconds_t = 20_000
    static let lidCommandSliceSeconds: TimeInterval = 0.05
    /// After macOS says it will log out, restart or shut down, how long Lockjaw holds back from
    /// telling a shut Mac to sleep (if the logout was cancelled, normal rules apply again).
    static let powerOffCancelledAfterSeconds: TimeInterval = 120
    /// After the lid opens, how many failed tries at restoring the brightness (once a second;
    /// the display may still be coming back) before it's logged as failed (it keeps trying).
    static let dimRestoreTries = 10
    /// The screen brightness Lockjaw sets while the lid is closed (0 = backlight off).
    static let lidClosedBrightness: Float = 0
    /// Privacy cover (Settings → Privacy): its fade, the darkening over the blur, its words.
    static let coverFadeSeconds: TimeInterval = 0.35
    static let coverDimAlpha: CGFloat = 0.35
    static let coverText = "Locked · work keeps running"
    /// The owner's own cover text: one line, at most this many characters.
    static let coverTextMaxLength = 60
    /// Animations (Settings → Look): today's look by default.
    static let defaultLockAnimation = LockAnimationStyle.glassRings
    static let defaultIconAnimation = IconAnimationStyle.lockDrop
    /// Iris, Curtain and Pulse: how long each runs (lock and unlock alike).
    static let simpleAnimationSeconds = 0.9
    /// Pulse: the centre glow's share of that time, and when the ring sets off (share).
    static let pulseGlowShare = 0.5
    static let pulseRingStartShare = 0.1
    /// Settings' Preview: the pause between the lock and the unlock animation.
    static let animationPreviewPauseSeconds = 0.6
    static let coverTextSize: CGFloat = 15
    static let coverTextAlpha: CGFloat = 0.7
    /// The Settings window: its width, and its tallest height. On a shorter screen it is
    /// made to fit, with this much room left; the settings scroll inside it.
    static let settingsWindowWidth: CGFloat = 760
    static let settingsSidebarWidth: CGFloat = 190
    /// Around the message under a Settings page and the signature under the sidebar.
    static let settingsMessagePadding = CGSize(width: 20, height: 10)
    static let settingsWindowMaxHeight: CGFloat = 640
    static let settingsWindowScreenMargin: CGFloat = 80
    /// Menu bar icon animations: the lock dropping in, lifting away, frames per second, how
    /// high it starts (icon grid units) and how much it squashes on landing.
    static let menuIconLockSeconds: TimeInterval = 0.6
    static let menuIconUnlockSeconds: TimeInterval = 0.45
    static let menuIconFramesPerSecond = 30.0
    static let menuIconDropHeight = 6.0
    static let menuIconSquash = 0.18
    /// The "How to use" and "Check for Updates" windows (the guide also fits short screens).
    static let infoWindowWidth: CGFloat = 460
    static let howToWindowHeight: CGFloat = 600
    /// How often the Settings window re-checks the macOS permissions.
    static let settingsRefreshSeconds: TimeInterval = 2

    // Surprise: the fake search (Cmd+Space or the Spotlight menu bar icon) and its reveal
    static let defaultSurpriseText = "This Mac is locked"
    /// The fake search is off until the owner turns it on (then it scans the installed apps).
    static let defaultSurpriseEnabled = false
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
    /// Where updates come from. Lockjaw goes online only when the owner opens Check for
    /// Updates: it asks GitHub's public release API for the latest release, and on Update
    /// Now downloads that release's zip (only from releaseDownloadPrefix).
    static let latestReleaseURL = "https://github.com/Rsng-Phoenix/lockjaw/releases/latest"
    static let projectPageURL = "https://github.com/Rsng-Phoenix/lockjaw"
    static let releaseAPIURL = "https://api.github.com/repos/Rsng-Phoenix/lockjaw/releases/latest"
    static let releaseDownloadPrefix = "https://github.com/Rsng-Phoenix/lockjaw/releases/download/"
    static let releaseZipName = "\(appName)-macOS.zip"
    /// How long one request may stay silent, and how long a whole download may take.
    static let updateRequestTimeout: TimeInterval = 15
    static let updateDownloadTimeout: TimeInterval = 180
    /// After Restart to Update, how long the swap waits for this copy to quit (checking every
    /// updateQuitPollSeconds). Quitting first puts lid settings back, which can take up to
    /// lidRestoreWorstSeconds. Past that it doesn't swap: it waits for the quit, then reopens
    /// the app as it was.
    static let updateQuitWaitSeconds = lidRestoreWorstSeconds + 15
    static let updateQuitPollSeconds = 0.1
    /// The temp folder name start of a downloaded update (the helper refuses any other folder),
    /// and the longest unzip or signature check allowed.
    static let updateFolderPrefix = "\(appName)-update-"
    static let updateToolTimeout: TimeInterval = 60
    /// If Lockjaw still hasn't quit this long after updateQuitWaitSeconds, the swap helper gives
    /// up without reopening it.
    static let updateHelperMaxWaitSeconds: TimeInterval = 600
    /// Hosts a download may be redirected to (GitHub hands release files over from its own
    /// download servers); any other redirect is refused.
    static let updateAllowedHostSuffixes = [".github.com", ".githubusercontent.com"]
    static let updateAllowedHosts = ["github.com"]
    /// Tools the update runs (unzip, signature check, the swap helper's shell and renames,
    /// opening the app, the system log).
    static let unzipTool = "/usr/bin/ditto"
    /// Copies the checked app next to the installed one (ditto keeps the bundle intact).
    static let copyTool = "/usr/bin/ditto"
    /// Shows the alert when a swap leaves no app to open (runs an AppleScript line).
    static let alertTool = "/usr/bin/osascript"
    static let codesignTool = "/usr/bin/codesign"
    static let shellTool = "/bin/sh"
    static let moveTool = "/bin/mv"
    static let openTool = "/usr/bin/open"
    static let systemLogger = "/usr/bin/logger"
    /// Tells Finder about the swapped app (as install.sh does).
    static let launchServicesRegister = "/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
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
