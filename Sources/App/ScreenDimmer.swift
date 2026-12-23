import AppKit

/// Turns the built-in screen's brightness down and back, for two reasons that can overlap:
/// lid-closed mode (while the lid is shut) and the black cover's blackout (while nobody uses
/// a locked Mac). One saved brightness serves both, so neither saves the other's 0; it's put
/// back once neither wants it dark. Uses macOS's private DisplayServices (no public API sets
/// brightness); for the lid, if that's missing, a black window covers the built-in screen
/// instead. The old brightness is saved, so a crash while dimmed is undone at the next start.
final class ScreenDimmer {
    static let shared = ScreenDimmer()

    /// Who wants the screen dark now.
    private var lidDark = false
    private(set) var blackoutDark = false
    /// Quitting: nothing is dimmed any more.
    private var stopped = false
    private var reportedBlackoutFailure = false
    private var reportedNoCoverScreen = false

    /// Lockjaw is quitting: from now on nothing dims the screen (only putting back works).
    func stop() { stopped = true }
    private typealias GetBrightness = @convention(c) (CGDirectDisplayID, UnsafeMutablePointer<Float>) -> Int32
    private typealias SetBrightness = @convention(c) (CGDirectDisplayID, Float) -> Int32
    private var cover: NSWindow?
    private var restoreTries = 0
    private var reportedNoDisplay = false

    /// The lid opened: a pending restore gets its full number of tries again.
    func lidOpened() { restoreTries = 0 }

    private lazy var services: (get: GetBrightness, set: SetBrightness)? = {
        guard let handle = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_LAZY),
              let get = dlsym(handle, "DisplayServicesGetBrightness"),
              let set = dlsym(handle, "DisplayServicesSetBrightness") else { return nil }
        return (unsafeBitCast(get, to: GetBrightness.self), unsafeBitCast(set, to: SetBrightness.self))
    }()

    private var saved: (brightness: Float, display: CGDirectDisplayID)? {
        get {
            let defaults = UserDefaults.standard
            guard defaults.object(forKey: SettingsKeys.dimmedBrightness) != nil else { return nil }
            // (A display number that can't be one counts as none: the built-in one is used first.)
            return (defaults.float(forKey: SettingsKeys.dimmedBrightness),
                    CGDirectDisplayID(exactly: defaults.integer(forKey: SettingsKeys.dimmedDisplay)) ?? 0)
        }
        set {
            let defaults = UserDefaults.standard
            if let newValue {
                defaults.set(newValue.brightness, forKey: SettingsKeys.dimmedBrightness)
                defaults.set(Int(newValue.display), forKey: SettingsKeys.dimmedDisplay)
            } else {
                defaults.removeObject(forKey: SettingsKeys.dimmedBrightness)
                defaults.removeObject(forKey: SettingsKeys.dimmedDisplay)
            }
        }
    }

    private static var builtInDisplay: CGDirectDisplayID? {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: Config.maxDisplays)
        guard CGGetOnlineDisplayList(UInt32(Config.maxDisplays), &ids, &count) == .success else { return nil }
        return ids.prefix(Int(count)).first { CGDisplayIsBuiltin($0) != 0 }
    }

    /// Lid-closed mode: dark while the lid is shut.
    func dim() {
        guard DimRules.step(wantsDark: true, otherWantsDark: blackoutDark, alreadyDark: isDark,
                            stopping: stopped) == .saveAndDim else {
            if !stopped { lidDark = true }
            return
        }
        lidDark = true
        guard let display = Self.builtInDisplay else {
            // With the lid shut macOS may take the built-in screen offline (then it's dark anyway).
            if !reportedNoDisplay { log.notice("lid.dim skipped reason=built-in-display-offline") }
            reportedNoDisplay = true
            return
        }
        reportedNoDisplay = false
        var current: Float = 0
        if let services, services.get(display, &current) == 0 {
            saved = (current, display)   // saved first: a crash right after still restores it
            if services.set(display, Config.lidClosedBrightness) == 0 {
                log.notice("lid.dim method=brightness")
                return
            }
            saved = nil
        }
        showCover(on: display)
    }

    /// Lid-closed mode no longer wants it dark (the blackout may still).
    func restore() {
        lidDark = false
        removeCover()   // (if its black window was all that made it dark, the blackout dims for real next time)
        if DimRules.step(wantsDark: false, otherWantsDark: blackoutDark, alreadyDark: saved != nil) == .restore {
            restoreSaved()
        }
    }

    /// A brightness is saved or the lid's black window is up.
    private var isDark: Bool { saved != nil || cover != nil }

    /// The black cover's blackout on or off. No cover fallback: the black cover is already up.
    /// Counts as on only once the screen really is dark, so a try that failed (the built-in
    /// screen offline with the lid shut, a brightness call refused) is made again next check.
    func setBlackout(_ dark: Bool) {
        guard dark else {
            reportedBlackoutFailure = false   // said again if the next dim fails too
            guard blackoutDark else { return }
            blackoutDark = false
            if DimRules.step(wantsDark: false, otherWantsDark: lidDark, alreadyDark: saved != nil) == .restore {
                // (If it can't yet, the value stays saved and is tried again.) Outside the log
                // line: its arguments aren't run when logging is off.
                let restored = restoreSaved()
                log.notice("blackout.lit restored=\(restored, privacy: .public)")
            }
            return
        }
        if blackoutDark {
            keepDark()
            return
        }
        guard DimRules.step(wantsDark: true, otherWantsDark: lidDark, alreadyDark: isDark,
                            stopping: stopped) == .saveAndDim else {
            if !stopped { blackoutDark = true }   // already dark (the lid)
            return
        }
        var current: Float = 0
        guard let display = Self.builtInDisplay, let services, services.get(display, &current) == 0 else {
            reportBlackoutFailure()
            return
        }
        saved = (current, display)   // saved first: a crash right after still restores it
        if services.set(display, Config.blackoutBrightness) == 0 {
            blackoutDark = true
            reportedBlackoutFailure = false
            log.notice("blackout.dark")
        } else {
            saved = nil
            reportBlackoutFailure()
        }
    }

    /// While the blackout has it dark: if something raised the brightness meanwhile (automatic
    /// brightness), it's set back to dark. The lid's own dark screen is left to the lid.
    /// (Looked at once a second at most: the check runs 5 times a second for the whole lock.)
    private func keepDark() {
        let now = ProcessInfo.processInfo.systemUptime
        guard !stopped, !lidDark, saved != nil, now - keptDarkAt >= Config.blackoutKeepDarkSeconds,
              let services, let display = Self.builtInDisplay else { return }
        keptDarkAt = now
        var current: Float = 0
        guard services.get(display, &current) == 0,
              current > Config.blackoutBrightness + Config.darkBrightnessMargin else { return }
        let status = services.set(display, Config.blackoutBrightness)
        if status != 0, !reportedKeepDarkFailure {
            reportedKeepDarkFailure = true
            log.error("blackout.keep-dark failed status=\(status, privacy: .public)")
        } else if status == 0 {
            reportedKeepDarkFailure = false
        }
    }
    private var keptDarkAt: TimeInterval = 0
    private var reportedKeepDarkFailure = false

    /// Tried again every check; said once until it works.
    private func reportBlackoutFailure() {
        if !reportedBlackoutFailure {
            let reason = Self.builtInDisplay == nil ? "no-built-in-display" : "brightness-refused"
            log.notice("blackout.skipped reason=\(reason, privacy: .public)")
        }
        reportedBlackoutFailure = true
    }

    /// At start: a brightness a crash left saved is put back only if the screen is still dark
    /// (if the owner has set a brightness since, that one stays).
    func restoreLeftover() {
        guard saved != nil else { return }
        var current: Float = 0
        if let services, let display = Self.builtInDisplay, services.get(display, &current) == 0,
           current > max(Config.lidClosedBrightness, Config.blackoutBrightness) + Config.darkBrightnessMargin {
            self.saved = nil
            log.notice("lid.dim leftover-dropped reason=brightness-changed")
            return
        }
        restoreSaved()
    }

    /// Everything back, whoever wanted it dark (quitting).
    func restoreEverything() {
        lidDark = false
        blackoutDark = false
        restoreSaved()
        removeCover()
    }

    func removeCover() {
        // A blackout that only counted as dark through this cover isn't dark any more.
        if cover != nil, saved == nil { blackoutDark = false }
        cover?.orderOut(nil)
        cover = nil
    }

    /// Puts a saved brightness back (also one left by a crash). If the display isn't back yet,
    /// it's kept and tried again (once a second, up to Config.dimRestoreTries times).
    /// The value is never dropped while it couldn't be put back (a later dim would save the 0):
    /// each call tries again (the lid's refresh calls it every second while the lid is open),
    /// and after dimRestoreTries failures it's logged once.
    @discardableResult
    func restoreSaved() -> Bool {
        guard let saved else { return true }
        // The built-in screen now (its number can change after a restart), else the saved one.
        if let services, services.set(Self.builtInDisplay ?? saved.display, saved.brightness) == 0 {
            log.notice("lid.dim restored")
            restoreTries = 0
            self.saved = nil
            return true
        }
        restoreTries += 1
        if restoreTries == Config.dimRestoreTries { log.error("lid.dim restore-failed") }
        return false
    }

    private func showCover(on display: CGDirectDisplayID) {
        guard let screen = NSScreen.screens.first(where: {
            ($0.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value == display
        }) else {
            if !reportedNoCoverScreen {
                reportedNoCoverScreen = true   // (tried again every second; said once)
                log.notice("lid.dim cover-skipped reason=no-screen")
            }
            return
        }
        reportedNoCoverScreen = false
        let window = NSWindow(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.backgroundColor = .black
        window.level = .screenSaver
        window.ignoresMouseEvents = true
        window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        window.isReleasedWhenClosed = false
        window.setFrame(screen.frame, display: true)
        window.orderFrontRegardless()
        cover = window
        log.notice("lid.dim method=cover")
    }
}
