import AppKit
import Carbon
import Combine
import SwiftUI

/// Menu bar icon, Settings window and wiring between the lock and the idle timer.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let statusMenu = NSMenu()
    private let lockController = LockController()
    private let idleWatcher = IdleWatcher()
    private let settings = AppSettings.shared
    private lazy var settingsModel = SettingsModel(passwordIsSet: lockController.record != nil)
    private var settingsWindow: NSWindow?
    private var quitWindow: NSWindow?
    private let quitModel = QuitModel()
    /// Set only after the app's password, Touch ID or the Mac password was given.
    private var quitApproved = false
    /// The 1-second refresh (icon, Keep Awake, lid-closed mode, secure-typing warning).
    private var refreshTimer: Timer?
    /// What the menu bar icon shows now, the lock state it last showed, and the animation
    /// (lock dropping in / lifting away) while it plays.
    private var currentLook: IconLook?
    private var shownLocked = false
    private var iconTimer: Timer?
    private var iconAnimator = IconAnimator()

    /// The menu's status lines: the lock, then Keep Awake (what keeps the Mac awake and for how
    /// long), then what stays on while it does (the screen, a closed lid).
    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let awakeLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private let awakeDetailLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    /// The main menu is open: its status lines are kept current every second.
    private var statusMenuOpen = false
    private lazy var settingsItem = NSMenuItem(title: "Settings…",
                                               action: #selector(openSettingsFromMenu),
                                               keyEquivalent: ",")
    private lazy var howToItem = NSMenuItem(title: "How to Use \(Config.appName)",
                                            action: #selector(openHowTo), keyEquivalent: "")
    private lazy var updateItem = NSMenuItem(title: "Check for Updates…",
                                             action: #selector(openUpdates), keyEquivalent: "")
    /// Auto-lock is paused until then (Pause.untilResumed = until the owner resumes it).
    /// Not saved: quitting or restarting the app ends a pause.
    private var pausedUntil: Date?
    private var autoLockPaused: Bool { Pause.isActive(until: pausedUntil, now: Date()) }
    private lazy var pauseItem = NSMenuItem(title: "Pause Auto-Lock", action: nil, keyEquivalent: "")
    private lazy var resumeItem = NSMenuItem(title: "Resume Auto-Lock", action: #selector(resumeAutoLock),
                                             keyEquivalent: "")
    /// The Keep Awake session from the menu, if any. Not saved: quitting or restarting the
    /// app ends it, like a pause.
    private var awakeSession: AwakeSession?
    /// The menu choice that started it (the Keep Awake menu's title and tick).
    private var awakeChoice: AwakeChoice?
    private var keepAwakeOn: Bool { awakeSession != nil }
    /// While a file is downloading: its watch, the last answer, and when its size was read.
    private var downloadWatch = DownloadWatch(now: Date())
    private var downloadReadFailedLogged = false
    /// The download is read off the main thread (a file on a share that stops answering would
    /// otherwise hold up the lock's input catcher); one read at a time.
    /// (On a shared background queue: a read that hangs never holds up the next session's.)
    private var downloadReadInFlight = false
    /// Each session's number: a read that comes back for an older one is dropped.
    private var downloadSession = 0
    private var downloadGoing = true
    private var downloadCheckedAt = Date.distantPast
    /// Low battery is pausing the while-locked keep-awake (shown in the menu).
    private var batteryPausesAwake = false
    /// How the last Keep Awake session ended, shown in the menu until the next one starts
    /// (only for endings the owner didn't choose: time up, low battery…).
    private var lastAwakeEnd: AwakeEnd?
    /// "While an App Is Running": filled with the running apps each time it opens.
    private let runningAppsMenu = NSMenu()
    private let powerKeeper = PowerKeeper()
    let lidKeeper = LidKeeper()
    private lazy var keepAwakeItem = NSMenuItem(title: "Keep Awake", action: nil, keyEquivalent: "")
    /// The Keep Awake menu's choices, ticked when theirs is running.
    private var indefinitelyItem: NSMenuItem?
    private var lengthItems: [NSMenuItem] = []   // the Minutes and Hours menus
    private var untilTimeItem: NSMenuItem?
    private var customItem: NSMenuItem?
    private var whileAppItem: NSMenuItem?
    private var whileDownloadingItem: NSMenuItem?
    private lazy var keepAwakeOffItem = NSMenuItem(title: "Turn Off Keep Awake",
                                                   action: #selector(turnOffKeepAwake), keyEquivalent: "")
    private lazy var allowDisplaySleepItem = NSMenuItem(title: "Allow Display Sleep",
                                                        action: #selector(toggleAllowDisplaySleep),
                                                        keyEquivalent: "")
    private lazy var lowBatteryItem = NSMenuItem(title: "", action: #selector(toggleStopOnLowBattery),
                                                 keyEquivalent: "")
    /// Scans the installed apps the first time the fake search is on (it starts off).
    private var surpriseObserver: AnyCancellable?
    private var keepAwakeOptionsObserver: AnyCancellable?
    private var howToWindow: NSWindow?
    /// First start without a password: show the guide once Settings is closed.
    private var howToAfterSettings = false
    private var updateWindow: NSWindow?
    private let updateModel = UpdateModel()
    /// A checked update waiting for the owner to approve quitting (Restart to Update).
    private var pendingUpdate: (app: URL, version: String)?
    /// The update's helper started: its staged app must not be removed on quit.
    private var updateStarted = false
    /// Past the "another copy is running" checks. A copy that stops there must not touch the
    /// shared state (lid-close sleep, downloads) of the copy that is running.
    private var didStart = false
    private var quitSignalSources: [DispatchSourceSignal] = []
    /// The quit's put-back of lid settings has started (it runs once).
    private var quitPutBackStarted = false
    private lazy var quitItem = NSMenuItem(title: "Quit \(Config.appName)…",
                                           action: #selector(quitFromMenu), keyEquivalent: "q")
    private lazy var lockItem = NSMenuItem(title: "Lock Now", action: #selector(lockFromMenu),
                                           keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !anotherCopyIsRunning() else {
            NSApp.terminate(nil)
            return
        }
        guard !oldVersionIsRunning() else {
            // Two copies would both block input, each wanting its own password.
            NSApp.activate(ignoringOtherApps: true)
            let alert = NSAlert()
            alert.messageText = "\(Config.legacyAppName) is still running"
            alert.informativeText = "\(Config.appName) is the new version of \(Config.legacyAppName). "
                + "Quit \(Config.legacyAppName) from its menu bar icon, "
                + "then open \(Config.appName) again. Your settings and password carry over."
            alert.runModal()
            NSApp.terminate(nil)
            return
        }
        // Only this copy runs now: a crash or force-quit may have left lid-close sleep off, or
        // an update download in the temp folder.
        didStart = true
        watchQuitSignals()
        lidKeeper.undoLeftovers()
        Updater.removeLeftoverDownloads()
        lockController.record = PasswordStore.load()
        surpriseObserver = settings.$surpriseEnabled.sink { [weak self] isOn in
            if isOn { self?.lockController.appCatalog.loadIfNeeded() }
        }
        lockController.safetyUnlockAfter = LaunchOptions.safetyUnlockSeconds()
        lockController.lastRealActivity = { [weak self] in self?.idleWatcher.lastRealActivity ?? 0 }
        lidKeeper.onLidOpened = { [weak self] in self?.lockController.lidOpened() }
        lockController.onStateChange = { [weak self] _ in
            self?.idleWatcher.markActive()
            // Not inside lock()/unlock(): the refresh may run pmset, which turns the run loop
            // while it waits, and a second lock or unlock (or the idle timer) could run mid-way.
            DispatchQueue.main.async { self?.refreshIcon() }
        }

        settingsModel.onPasswordSaved = { [weak self] record in self?.lockController.record = record }
        settingsModel.onLockNow = { [weak self] in self?.lockNow(fromIdle: false) }
        settingsModel.onPreviewAnimation = { [weak self] in self?.lockController.previewAnimation() }
        settingsModel.installedAppNames = { [weak self] in self?.lockController.appCatalog.installedNames ?? [] }
        settingsModel.lidKeeper = lidKeeper
        settingsModel.onCheckUpdates = { [weak self] in self?.openUpdates() }
        settingsModel.onKeepAwake = { [weak self] choice, app in
            // (After the click has finished, as the menu's dialog actions do.)
            DispatchQueue.main.async { self?.keepAwakeFromSettings(choice, app: app) }
        }
        settingsModel.onTurnOffKeepAwake = { [weak self] in self?.turnOffKeepAwake() }
        settingsModel.listRunningApps = { [weak self] in
            let apps = self?.runningApps() ?? []
            // (Two different apps with one name: the ID tells them apart; the menu has icons.)
            let names = apps.map(\.name)
            return apps.map { app in
                RunningApp(id: app.id, name: names.filter { $0 == app.name }.count > 1 ? "\(app.name) (\(app.id))" : app.name)
            }
        }
        // Settings' Keep Awake switches take effect at once, as the menu's do.
        keepAwakeOptionsObserver = settings.$keepAwakeAllowDisplaySleep.map { _ in () }
            .merge(with: settings.$keepAwakeStopOnLowBattery.map { _ in () })
            .dropFirst(2)
            .sink { [weak self] in self?.refreshIconAfterMenu() }

        idleWatcher.idleLimit = { [weak self] in
            // Not while Apple's Touch ID / password panel is open: locking would leave it on
            // screen, and its password box would take the keys the lock should hear.
            guard let self, self.lockController.state == .unlocked,
                  self.lockController.canLock, !OwnerCheck.holdsAutoLock, !self.autoLockPaused,
                  !self.lockController.isPreviewing else { return nil }
            return self.settings.autoLockAfter
        }
        idleWatcher.onIdle = { [weak self] in self?.lockNow(fromIdle: true) }
        idleWatcher.mouseMovementCounts = { [weak self] in self?.settings.mouseMovementCounts ?? true }
        idleWatcher.start()
        lockController.watchSystemLock()
        // Logging out, restarting or shutting down: lid settings are still put back on quit,
        // but the Mac isn't told to sleep in the middle of it.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.willPowerOffNotification, object: nil, queue: .main
        ) { [weak self] _ in self?.lidKeeper.systemMayPowerOff() }

        setUpStatusItem()
        // While locked, warn in the menu bar if another app's secure typing hides keys from us.
        // Common modes: it also runs while a menu or a dialog is open, so a Keep Awake session
        // still ends on time and low battery is still noticed.
        let timer = Timer(timeInterval: Config.idleCheckSeconds, repeats: true) { [weak self] _ in
            self?.refreshIcon()
        }
        timer.tolerance = Config.idleCheckSeconds * Config.timerToleranceFraction
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer

        if CommandLine.arguments.contains(Config.previewArgument) {
            lockController.preview()
            return
        }
        reportUpdateResult()
        if !Permissions.allGranted { Permissions.requestMissing() }
        if lockController.record == nil || !Permissions.accessibility {
            // First the setup; the guide follows when Settings closes, so it is never hidden.
            howToAfterSettings = true
            openSettings()
        } else {
            showHowToOnFirstStart()
        }
    }

    // MARK: Locking

    private func lockNow(fromIdle: Bool) {
        // A focused password box in Settings turns on secure typing, which would hide
        // keys from the lock. Drop its focus (that switches secure typing off), then close.
        releasePasswordBoxFocus()
        OwnerCheck.cancel()
        settingsWindow?.close()
        quitWindow?.close()
        howToWindow?.close()
        updateWindow?.close()
        DispatchQueue.main.async { [weak self] in
            guard let self, let failure = self.lockController.lock() else { return }
            log.notice("lock.refused reason=\(String(describing: failure), privacy: .public)")
            if !fromIdle { self.openSettings() }
        }
    }

    @objc private func lockFromMenu() {
        lockNow(fromIdle: false)
    }

    // MARK: Menu bar

    private func setUpStatusItem() {
        // Sized by macOS like the icons next to it (same padding, same highlight width).
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        let menu = statusMenu
        menu.delegate = self
        // Items are enabled by hand in menuWillOpen; with auto-enabling on, isEnabled is ignored.
        menu.autoenablesItems = false
        for line in [statusLine, awakeLine, awakeDetailLine] {
            line.isEnabled = false
            menu.addItem(line)
        }
        menu.addItem(.separator())
        lockItem.target = self
        menu.addItem(lockItem)
        pauseItem.submenu = pauseMenu()
        menu.addItem(pauseItem)
        resumeItem.target = self
        menu.addItem(resumeItem)
        keepAwakeItem.submenu = keepAwakeMenu()
        menu.addItem(keepAwakeItem)
        keepAwakeOffItem.target = self
        menu.addItem(keepAwakeOffItem)
        menu.addItem(.separator())
        settingsItem.target = self
        menu.addItem(settingsItem)
        howToItem.target = self
        menu.addItem(howToItem)
        updateItem.target = self
        menu.addItem(updateItem)
        menu.addItem(.separator())
        quitItem.target = self
        menu.addItem(quitItem)
        // Left click opens the menu; right click (or Control-click) locks at once. The lock
        // fires on the right-button press, not its release: a release only counts when the
        // pointer is still exactly on the icon, which made right-click-to-lock easy to miss.
        // (The blocker always lets that press's release through; see PressTracker.)
        item.button?.target = self
        item.button?.action = #selector(statusIconClicked)
        item.button?.sendAction(on: [.leftMouseUp, .rightMouseDown])
        statusItem = item
        refreshIcon()
    }

    @objc private func statusIconClicked() {
        guard let event = NSApp.currentEvent else { return }
        // The button also reports the right-button release (its click tracking ends on any
        // button's release). That release belongs to a right-click that already locked on the
        // press: it must not count as a left click and open the menu.
        if event.type == .rightMouseUp { return }
        let isRightClick = event.type == .rightMouseDown || event.modifierFlags.contains(.control)
        if isRightClick {
            log.notice("lock.requested source=right-click")
            lockNow(fromIdle: false)
            return
        }
        // Attach the menu only for this click, so right-click stays free for locking.
        statusItem?.menu = statusMenu
        statusItem?.button?.performClick(nil)
        statusItem?.menu = nil
    }

    /// The running-apps submenu is built just before it shows (an empty submenu may not open,
    /// so this, not menuWillOpen, fills it).
    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === runningAppsMenu { fillRunningAppsMenu() }
    }

    func menuWillOpen(_ menu: NSMenu) {
        guard menu === statusMenu else { return }
        statusMenuOpen = true
        showStatusLines()   // (also the items that follow the state; again every second while open)
        allowDisplaySleepItem.state = settings.keepAwakeAllowDisplaySleep ? .on : .off
        lowBatteryItem.state = settings.keepAwakeStopOnLowBattery ? .on : .off
        lowBatteryItem.title = "Stop When Battery Is Below \(settings.keepAwakeLowBatteryPercent)%"
        lowBatteryItem.isHidden = PowerKeeper.battery() == nil   // a Mac with no battery
    }

    func menuDidClose(_ menu: NSMenu) {
        if menu === statusMenu { statusMenuOpen = false }
    }

    private func lockLineText() -> String {
        if lockController.record == nil { return "Set a password to start" }
        if !Permissions.accessibility { return "Needs Accessibility permission" }
        return lockStatusText()
    }

    /// Keep Awake in words: what keeps the Mac awake and for how long, then (while it's kept
    /// awake) whether the screen stays on and what a closed lid does.
    private func awakeLineTexts() -> (main: String, detail: String?) {
        let lines = awakeLines()
        // Lid-closed mode's changes that couldn't be put back keep the Mac changed whatever
        // else is going on: said first.
        var leftovers: [String] = []
        if lidKeeper.restoreFailed {
            leftovers.append("Sleep is still off: \(Config.appName) couldn't turn it back on (see Settings → Lid & Heat)")
        }
        if lidKeeper.lowPowerRestoreFailed {
            leftovers.append("Low Power Mode is still on: \(Config.appName) couldn't turn it off (see Settings → Lid & Heat)")
        }
        let detail = (leftovers + [lines.detail].compactMap { $0 }).joined(separator: " · ")
        return (lines.main, detail.isEmpty ? nil : detail)
    }

    private func awakeLines() -> (main: String, detail: String?) {
        let level = powerKeeper.level
        if let session = awakeSession {
            if level == .none { return ("Keep Awake couldn't start (macOS refused)", nil) }
            return (AwakeText.sessionLine(session, now: Date(), clock: Self.clockText), awakeDetailText(level))
        }
        if batteryPausesAwake { return ("Not keeping awake while locked: battery low", nil) }
        if lockController.state == .locked, settings.lockedAwakeMode != .followMac {
            if level == .none { return ("Couldn't keep awake while locked (macOS refused)", nil) }
            return ("Keeping awake while locked", awakeDetailText(level))
        }
        let whileLocked = settings.lockedAwakeMode == .followMac ? "" : " · keeps awake while locked"
        let ended = lastAwakeEnd.map { " · last one ended: \(Self.endText($0))" } ?? ""
        return ("Keep Awake off now\(whileLocked)\(ended)", nil)
    }

    private func awakeDetailText(_ level: AwakeLevel) -> String {
        let screen = ScreenDimmer.shared.blackoutDark ? "Screen fully dark until you touch it"
            : level == .display ? "Screen stays on" : "Screen may turn off"
        return [screen, lidKeeper.closedLidStatus.menuText].compactMap { $0 }.joined(separator: " · ")
    }

    /// "9:30 PM" today, with the date on other days.
    private static func clockText(_ date: Date) -> String {
        date.formatted(date: Calendar.current.isDateInToday(date) ? .omitted : .abbreviated, time: .shortened)
    }

    /// The status lines in the menu (kept current while it's open) and in the icon's tooltip.
    private func showStatusLines() {
        let lock = lockLineText()
        let awake = awakeLineTexts()
        if statusMenuOpen {
            statusLine.title = lock
            awakeLine.title = awake.main
            awakeDetailLine.title = awake.detail ?? ""
            awakeDetailLine.isHidden = awake.detail == nil
            // A session or a pause can end while the menu is open: the items follow.
            showKeepAwakeChoice()
            keepAwakeOffItem.isHidden = !keepAwakeOn
            lockItem.isEnabled = lockController.canLock && lockController.state == .unlocked
            pauseItem.isHidden = autoLockPaused
            resumeItem.isHidden = !autoLockPaused
            pauseItem.isEnabled = lockController.state == .unlocked && settings.autoLock
            resumeItem.isEnabled = lockController.state == .unlocked
            keepAwakeItem.isEnabled = lockController.state == .unlocked
            keepAwakeOffItem.isEnabled = lockController.state == .unlocked
            // Their windows hold password boxes, whose secure typing would hide keys from the
            // lock; a remote or scripted click can still open this menu while locked.
            settingsItem.isEnabled = lockController.state == .unlocked
            quitItem.isEnabled = lockController.state == .unlocked
            howToItem.isEnabled = lockController.state == .unlocked
            updateItem.isEnabled = lockController.state == .unlocked
        }
        if settingsWindow?.isVisible == true {
            if settingsModel.awakeLine != awake.main { settingsModel.awakeLine = awake.main }
            if settingsModel.awakeDetail != awake.detail { settingsModel.awakeDetail = awake.detail }
            if settingsModel.awakeRunning != keepAwakeOn { settingsModel.awakeRunning = keepAwakeOn }
            if settingsModel.appPickerShown { settingsModel.refreshRunningApps() }
        }
        let tip = "\(Config.appName): \(lock)\n\(awake.main)\(awake.detail.map { "\n\($0)" } ?? "")\nClick for the menu, right-click to lock now"
        if statusItem?.button?.toolTip != tip { statusItem?.button?.toolTip = tip }
    }

    /// The Keep Awake menu's title names what's running, and that choice is ticked.
    private func showKeepAwakeChoice() {
        let choice = awakeSession == nil ? nil : awakeChoice
        keepAwakeItem.title = AwakeText.menuTitle(choice: choice, session: awakeSession, clock: Self.clockText)
        indefinitelyItem?.state = choice == .indefinitely ? .on : .off
        for parent in lengthItems {
            var anyOn = false
            for item in parent.submenu?.items ?? [] {
                let on = choice == .length(minutes: item.tag)
                item.state = on ? .on : .off
                anyOn = anyOn || on
            }
            parent.state = anyOn ? .on : .off
        }
        untilTimeItem?.state = choice == .untilTime ? .on : .off
        if case .custom = choice { customItem?.state = .on } else { customItem?.state = .off }
        whileAppItem?.state = choice == .whileApp ? .on : .off
        whileDownloadingItem?.state = choice == .whileDownloading ? .on : .off
    }

    private static func endText(_ end: AwakeEnd) -> String {
        switch end {
        case .timeUp: return "time's up"
        case .appQuit: return "the app quit"
        case .downloadDone: return "the download stopped"
        case .lowBattery: return "battery low"
        case .turnedOff: return "turned off"
        }
    }

    private func lockStatusText() -> String {
        if lockController.state == .locked { return "Locked" }
        if settings.autoLock, let until = pausedUntil, autoLockPaused {
            return until == Pause.untilResumed
                ? "Unlocked · auto-lock paused until you resume it"
                : "Unlocked · auto-lock paused until \(until.formatted(date: .omitted, time: .shortened))"
        }
        if settings.autoLock {
            return "Unlocked · locks after \(IdleTime.describe(settings.idleSeconds)) away"
        }
        return "Unlocked · auto-lock off"
    }

    private func refreshIcon() {
        if pausedUntil != nil, !autoLockPaused {
            pausedUntil = nil   // the pause ran out: auto-lock counts again from now on
            log.notice("pause.ended reason=time-up")
        }
        updateKeepAwake()
        showStatusLines()
        let keepingAwake = powerKeeper.level != .none
        if updateModel.keepingAwake != keepingAwake { updateModel.keepingAwake = keepingAwake }
        let locked = lockController.state == .locked
        if locked != shownLocked {
            shownLocked = locked
            // A motion already playing is always turned around (even if Reduce Motion came on
            // meanwhile), so it never plays the wrong way.
            // ("None" switches at once, like Reduce Motion.)
            if iconTimer != nil || (!NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
                                    && settings.iconAnimation != .none) {
                animateIcon(locking: locked)
                return
            }
        }
        guard iconTimer == nil else { return }   // the animation ends on the latest look
        showIcon(targetLook())
    }

    /// The icon for the current state: screen lit while the Mac is kept awake; locked = lock
    /// on the screen and the keyboard dark ("!" instead when secure typing hides keys).
    private func targetLook() -> IconLook {
        IconLook.current(locked: lockController.state == .locked,
                         secureTyping: Permissions.secureTypingIsOn, paused: autoLockPaused,
                         autoLock: settings.autoLock, keepingAwake: powerKeeper.level != .none)
    }

    private func showIcon(_ look: IconLook, description: String? = nil) {
        guard let button = statusItem?.button, look != currentLook else { return }
        button.image = MenuBarIcon.image(look, description: description ?? look.spokenState)
        currentLook = look
    }

    /// Locking drops the lock onto the screen (it squashes, clicks shut and the keyboard goes
    /// dark); unlocking opens it and lifts it away. IconAnimator turns a running motion around.
    private func animateIcon(locking: Bool) {
        iconAnimator.start(locking: locking, style: settings.iconAnimation)
        guard iconTimer == nil else { return }
        // The first frame counts as one frame (work done right after locking mustn't skip the
        // start), and time is measured on the uptime clock (a clock change can't skew it).
        var last: TimeInterval?
        let timer = Timer(timeInterval: 1 / Config.menuIconFramesPerSecond, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let now = ProcessInfo.processInfo.systemUptime
            let elapsed = last.map { now - $0 } ?? 1 / Config.menuIconFramesPerSecond
            last = now
            let target = self.targetLook()
            let frame = self.iconAnimator.step(elapsed, base: target)
            self.showIcon(frame, description: target.spokenState)
            if !self.iconAnimator.running {
                timer.invalidate()
                self.iconTimer = nil
                self.showIcon(self.targetLook())
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        iconTimer = timer
    }

    // MARK: Pausing auto-lock

    private func pauseMenu() -> NSMenu {
        let menu = NSMenu()
        for minutes in Config.pauseChoicesMinutes {
            let title = minutes < 60 ? "For \(minutes) minutes" : "For \(IdleTime.describe(minutes * 60))"
            let item = NSMenuItem(title: title, action: #selector(pauseFromMenu(_:)), keyEquivalent: "")
            item.tag = minutes
            item.target = self
            menu.addItem(item)
        }
        let custom = NSMenuItem(title: "Custom…", action: #selector(pauseCustom), keyEquivalent: "")
        custom.target = self
        menu.addItem(custom)
        menu.addItem(.separator())
        let forever = NSMenuItem(title: "Until I Turn It Back On", action: #selector(pauseUntilResumed),
                                 keyEquivalent: "")
        forever.target = self
        menu.addItem(forever)
        return menu
    }

    @objc private func pauseFromMenu(_ sender: NSMenuItem) {
        pause(minutes: sender.tag)
    }

    @objc private func pauseUntilResumed() {
        pausedUntil = Pause.untilResumed
        log.notice("pause.started until=resumed")
        refreshIconAfterMenu()
    }

    private func pauseCustomNow() {
        guard lockController.state == .unlocked else { return }
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Pause auto-lock for how long?"
        alert.informativeText = "Minutes, from 1 to \(Config.pauseMaxMinutes) (\(AwakeText.length(minutes: Config.pauseMaxMinutes))). Right-click the menu bar icon still locks at once."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: Config.dialogFieldWidth, height: Config.dialogFieldHeight))
        field.placeholderString = "minutes"
        alert.accessoryView = field
        alert.addButton(withTitle: "Pause")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard runDialog(alert) == .alertFirstButtonReturn else { return }
        guard let minutes = Pause.minutes(fromTyped: field.stringValue) else {
            let error = NSAlert()
            error.messageText = "Not paused"
            error.informativeText = "Type a whole number of minutes from 1 to \(Config.pauseMaxMinutes)."
            runDialog(error)
            return
        }
        pause(minutes: minutes)
    }

    private func pause(minutes: Int) {
        pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        log.notice("pause.started minutes=\(minutes, privacy: .public)")
        refreshIconAfterMenu()
    }

    @objc private func resumeAutoLock() {
        pausedUntil = nil
        log.notice("pause.ended reason=resumed")
        refreshIconAfterMenu()
    }

    // MARK: Keep Awake

    /// Asks macOS for what the lock setting and a Keep Awake session want right now. Runs
    /// with every icon refresh (each second, and each lock or unlock).
    private func updateKeepAwake() {
        let now = Date()
        let battery = PowerKeeper.battery()
        // Low battery stops both: a menu session ends; the while-locked setting waits until
        // the Mac is on power again.
        let batteryLow = KeepAwakeRules.batteryLow(stopOn: settings.keepAwakeStopOnLowBattery, battery: battery,
                                                   threshold: settings.keepAwakeLowBatteryPercent)
        if let session = awakeSession,
           let end = KeepAwakeRules.endReason(session, now: now, appRunning: appStillRunning(session),
                                              downloadGoing: downloadStillGoing(session, now: now),
                                              batteryLow: batteryLow) {
            endKeepAwake(end)
        }
        let level = KeepAwakeRules.level(
            locked: lockController.state == .locked, lockedMode: settings.lockedAwakeMode,
            sessionActive: keepAwakeOn, allowDisplaySleep: settings.keepAwakeAllowDisplaySleep,
            batteryLow: batteryLow)
        batteryPausesAwake = KeepAwakeRules.lockedAwakePaused(mode: settings.lockedAwakeMode, batteryLow: batteryLow)
        powerKeeper.apply(level)
        lidKeeper.update(keepingAwake: powerKeeper.level != .none, switches: settings.lidSwitches,
                         dimWhenClosed: settings.lidDimScreen, battery: battery,
                         lowBatteryPercent: settings.keepAwakeLowBatteryPercent)
    }

    private var batteryTooLowNow: Bool {
        KeepAwakeRules.batteryLow(stopOn: settings.keepAwakeStopOnLowBattery, battery: PowerKeeper.battery(),
                                  threshold: settings.keepAwakeLowBatteryPercent)
    }

    /// Before a Keep Awake dialog: on battery below the stop level a session would end at
    /// once, so say so now instead of after the owner filled it in.
    private func canStartKeepAwake() -> Bool {
        guard batteryTooLowNow else { return true }
        let alert = NSAlert()
        alert.messageText = "Keep Awake not started"
        alert.informativeText = "The battery is below \(settings.keepAwakeLowBatteryPercent)%. Plug in the charger, or turn off \"Stop When Battery Is Below \(settings.keepAwakeLowBatteryPercent)%\" in the Keep Awake menu or Settings → Keep Awake."
        runDialog(alert)
        return false
    }

    @discardableResult
    private func runDialog(_ alert: NSAlert) -> NSApplication.ModalResponse { Dialog.run(alert) }

    private func appStillRunning(_ session: AwakeSession) -> Bool {
        guard case .whileAppRunning(let bundleID, _) = session else { return true }
        return NSWorkspace.shared.runningApplications.contains { $0.bundleIdentifier == bundleID }
    }

    /// The file's size is read only every few seconds, and never more than a capped number
    /// of files (a folder pick would otherwise be walked every second on the main thread).
    private func downloadStillGoing(_ session: AwakeSession, now: Date) -> Bool {
        guard case .whileDownloading(let path) = session else { return true }
        if downloadReadInFlight {
            // A read that hangs counts as no change: the session still ends once it's quiet.
            return KeepAwakeRules.downloadStillGoing(exists: true, lastChange: downloadWatch.lastChange, now: now,
                                                     quietSeconds: Config.keepAwakeDownloadQuietSeconds)
        }
        guard now.timeIntervalSince(downloadCheckedAt) >= Config.keepAwakeDownloadCheckSeconds else {
            return downloadGoing
        }
        downloadCheckedAt = now
        downloadReadInFlight = true
        // A file that exists but can't be read counts as unchanged (its last state).
        let unreadable = downloadWatch.last ?? FileState(size: 0, modified: nil)
        let session = downloadSession
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let read = Self.fileState(atPath: path, unreadable: unreadable)
            DispatchQueue.main.async {
                // (A session that ended or changed meanwhile isn't this read's.)
                guard let self, session == self.downloadSession else { return }
                self.downloadReadInFlight = false
                guard case .whileDownloading(let current)? = self.awakeSession, current == path else { return }
                if let failure = read.failure, !self.downloadReadFailedLogged {
                    // Said once per session; it then ends only by going quiet.
                    self.downloadReadFailedLogged = true
                    log.notice("awake.download read-failed error=\(failure, privacy: .public)")
                }
                self.downloadGoing = self.downloadWatch.note(read.state, now: Date(),
                                                             quietSeconds: Config.keepAwakeDownloadQuietSeconds)
            }
        }
        return downloadGoing
    }

    /// A file's size and last change, or a package's totals (Safari downloads into a
    /// .download package). Some download tools set the full size first, so the date counts too.
    /// (Runs off the main thread: reads only, logs nothing.)
    private static func fileState(atPath path: String, unreadable: FileState) -> (state: FileState?, failure: String?) {
        let fileManager = FileManager.default
        var isFolder: ObjCBool = false
        guard fileManager.fileExists(atPath: path, isDirectory: &isFolder) else { return (nil, nil) }
        let keys: Set<URLResourceKey> = [.fileSizeKey, .contentModificationDateKey]
        guard isFolder.boolValue else {
            do {
                let values = try URL(fileURLWithPath: path).resourceValues(forKeys: keys)
                return (FileState(size: Int64(values.fileSize ?? 0), modified: values.contentModificationDate), nil)
            } catch {
                return (unreadable, error.localizedDescription)
            }
        }
        var state = FileState(size: 0, modified: nil)
        var counted = 0
        var walkFailure: String?
        let files = fileManager.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: Array(keys)) { _, error in
            if walkFailure == nil { walkFailure = error.localizedDescription }
            return false   // (the totals won't be used: stop walking)
        }
        guard let files else { return (unreadable, "the folder couldn't be listed") }
        while counted < Config.keepAwakeDownloadMaxFiles, let file = files.nextObject() as? URL {
            let values: URLResourceValues
            do {
                values = try file.resourceValues(forKeys: keys)
            } catch {
                // Like a folder that can't be walked: the read counts as unchanged.
                walkFailure = error.localizedDescription
                break
            }
            state.size += Int64(values.fileSize ?? 0)
            if let date = values.contentModificationDate, date > (state.modified ?? .distantPast) { state.modified = date }
            counted += 1
        }
        // A folder that couldn't be fully read counts as unchanged (said once, like a file).
        if let walkFailure { return (unreadable, walkFailure) }
        return (state, nil)
    }

    private func startKeepAwake(_ session: AwakeSession, choice: AwakeChoice, logText: String) {
        // (A lock can come while its dialog is open: nothing starts once locked.)
        guard lockController.state == .unlocked, canStartKeepAwake() else { return }
        if awakeSession != nil { log.notice("awake.ended reason=replaced") }
        lastAwakeEnd = nil
        awakeSession = session
        awakeChoice = choice
        downloadWatch = DownloadWatch(now: Date())
        downloadReadFailedLogged = false
        downloadSession += 1
        downloadReadInFlight = false
        downloadGoing = true
        downloadCheckedAt = .distantPast
        log.notice("awake.started \(logText, privacy: .public)")
        refreshIcon()
    }

    private func endKeepAwake(_ end: AwakeEnd) {
        guard awakeSession != nil else { return }   // already over (the timer ended it)
        awakeSession = nil
        awakeChoice = nil
        lastAwakeEnd = end == .turnedOff ? nil : end
        log.notice("awake.ended reason=\(end.rawValue, privacy: .public)")
    }

    private func keepAwakeMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        let indefinitely = menuItem("Indefinitely", #selector(keepAwakeIndefinitely))
        lengthItems = [lengthsItem("Minutes", minutes: Config.keepAwakeMinuteChoices),
                       lengthsItem("Hours", minutes: Config.keepAwakeHourChoices.map { $0 * 60 })]
        let untilTime = menuItem("Until a Time…", #selector(keepAwakeUntilTime))
        let custom = menuItem("Custom…", #selector(keepAwakeCustom))
        let apps = NSMenuItem(title: "While an App Is Running", action: nil, keyEquivalent: "")
        runningAppsMenu.delegate = self
        runningAppsMenu.autoenablesItems = false
        apps.submenu = runningAppsMenu
        let download = menuItem("While a File Is Downloading…", #selector(keepAwakeWhileDownloading))
        for item in [indefinitely] + lengthItems + [untilTime, custom, apps, download] { menu.addItem(item) }
        (indefinitelyItem, untilTimeItem, customItem, whileAppItem, whileDownloadingItem) =
            (indefinitely, untilTime, custom, apps, download)
        menu.addItem(.separator())
        allowDisplaySleepItem.target = self
        menu.addItem(allowDisplaySleepItem)
        lowBatteryItem.target = self
        menu.addItem(lowBatteryItem)
        return menu
    }

    private func menuItem(_ title: String, _ action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    /// A submenu of ready-made lengths ("For 5 min" … "For 1 h"); each item's tag is its minutes.
    private func lengthsItem(_ title: String, minutes: [Int]) -> NSMenuItem {
        let submenu = NSMenu()
        for length in minutes {
            let item = menuItem("For \(AwakeText.length(minutes: length))", #selector(keepAwakeFromMenu(_:)))
            item.tag = length
            submenu.addItem(item)
        }
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.submenu = submenu
        return item
    }

    /// The apps running now (those with a Dock icon), by name, each once (two copies of one
    /// app share its ID). The icon is read only for the menu.
    private func runningApps() -> [(id: String, name: String, app: NSRunningApplication)] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Config.bundleID }
            .compactMap { app -> (id: String, name: String, app: NSRunningApplication)? in
                guard let id = app.bundleIdentifier, seen.insert(id).inserted else { return nil }
                return (id, app.localizedName ?? id, app)
            }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    private func fillRunningAppsMenu() {
        runningAppsMenu.removeAllItems()
        let apps = runningApps()
        for app in apps {
            let item = menuItem(app.name, #selector(keepAwakeWhileApp(_:)))
            item.representedObject = [app.id, app.name]
            if case .whileAppRunning(let running, _) = awakeSession, running == app.id { item.state = .on }
            item.image = app.app.icon.map { icon in
                let small = icon.copy() as? NSImage ?? icon
                small.size = NSSize(width: Config.menuAppIconSize, height: Config.menuAppIconSize)
                return small
            }
            runningAppsMenu.addItem(item)
        }
        if apps.isEmpty {
            let none = NSMenuItem(title: "No apps running", action: nil, keyEquivalent: "")
            none.isEnabled = false
            runningAppsMenu.addItem(none)
        }
    }

    private func keepAwakeFromMenuNow(_ sender: NSMenuItem) {
        guard lockController.state == .unlocked else { return }
        keepAwake(minutes: sender.tag, choice: .length(minutes: sender.tag))
    }

    private func keepAwakeIndefinitelyNow() {
        guard lockController.state == .unlocked else { return }
        startKeepAwake(.until(KeepAwakeRules.untilTurnedOff), choice: .indefinitely, logText: "until=turned-off")
    }

    private func keepAwakeWhileAppNow(_ sender: NSMenuItem) {
        guard lockController.state == .unlocked else { return }
        guard let pair = sender.representedObject as? [String], pair.count == 2 else { return }
        keepAwakeWhileApp(id: pair[0], name: pair[1])
    }

    private func keepAwakeWhileApp(id: String, name: String) {
        startKeepAwake(.whileAppRunning(bundleID: id, name: name), choice: .whileApp, logText: "while-app=\(id)")
    }

    /// Settings' "Start Keep Awake": the same paths as the menu's items.
    private func keepAwakeFromSettings(_ choice: AwakeStartChoice, app: RunningApp?) {
        guard lockController.state == .unlocked else { return }
        switch choice {
        case .indefinitely: keepAwakeIndefinitelyNow()
        case .length(let minutes): keepAwake(minutes: minutes, choice: .length(minutes: minutes))
        case .untilTime: keepAwakeUntilTimeNow()
        case .custom: keepAwakeCustomNow()
        case .whileApp:
            // (The list may be a second old: an app that quit since isn't waited for.)
            guard let app, runningApps().contains(where: { $0.id == app.id }) else {
                settingsModel.refreshRunningApps()
                let alert = NSAlert()
                alert.messageText = "Keep Awake not started"
                alert.informativeText = "\(app?.name ?? "That app") isn't running any more. Pick an app that is."
                runDialog(alert)
                return
            }
            keepAwakeWhileApp(id: app.id, name: app.name)
        case .whileDownloading: keepAwakeWhileDownloadingNow()
        }
    }

    private func keepAwakeUntilTimeNow() {
        guard lockController.state == .unlocked, canStartKeepAwake() else { return }
        let picker = NSDatePicker()
        picker.datePickerElements = .hourMinute
        picker.datePickerStyle = .textFieldAndStepper
        picker.dateValue = Date().addingTimeInterval(Config.keepAwakeUntilTimeDefaultSeconds)
        picker.sizeToFit()
        let alert = NSAlert()
        alert.messageText = "Keep this Mac awake until what time?"
        alert.informativeText = "A time that has already come today (this minute too) means tomorrow."
        alert.accessoryView = picker
        alert.addButton(withTitle: "Keep Awake")
        alert.addButton(withTitle: "Cancel")
        guard runDialog(alert) == .alertFirstButtonReturn else { return }
        let parts = Calendar.current.dateComponents([.hour, .minute], from: picker.dateValue)
        guard let until = KeepAwakeRules.nextTime(hour: parts.hour ?? -1, minute: parts.minute ?? -1,
                                                  after: Date(), calendar: .current) else { return }
        startKeepAwake(.until(until), choice: .untilTime, logText: "until-time")
    }

    private func keepAwakeCustomNow() {
        guard lockController.state == .unlocked, canStartKeepAwake() else { return }
        let alert = NSAlert()
        alert.messageText = "Keep this Mac awake for how long?"
        alert.informativeText = "Minutes, from 1 to \(Config.keepAwakeMaxMinutes) (\(AwakeText.length(minutes: Config.keepAwakeMaxMinutes)))."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: Config.dialogFieldWidth, height: Config.dialogFieldHeight))
        field.placeholderString = "minutes"
        alert.accessoryView = field
        alert.addButton(withTitle: "Keep Awake")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard runDialog(alert) == .alertFirstButtonReturn else { return }
        guard let minutes = KeepAwakeRules.minutes(fromTyped: field.stringValue) else {
            let error = NSAlert()
            error.messageText = "Keep Awake not started"
            error.informativeText = "Type a whole number of minutes from 1 to \(Config.keepAwakeMaxMinutes)."
            runDialog(error)
            return
        }
        keepAwake(minutes: minutes, choice: .custom(minutes: minutes))
    }

    private func keepAwakeWhileDownloadingNow() {
        guard lockController.state == .unlocked, canStartKeepAwake() else { return }
        let panel = NSOpenPanel()
        panel.message = "Pick the file that is downloading. The Mac stays awake until it stops changing for \(IdleTime.describe(Int(Config.keepAwakeDownloadQuietSeconds))) or is renamed when done."
        panel.prompt = "Keep Awake"
        panel.canChooseFiles = true
        panel.canChooseDirectories = false   // a folder would be walked again and again
        panel.allowsMultipleSelection = false
        panel.directoryURL = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
        NSApp.activate(ignoringOtherApps: true)
        guard Dialog.withTimeout(closing: panel, { panel.runModal() }) == .OK, let url = panel.url else { return }
        startKeepAwake(.whileDownloading(path: url.path), choice: .whileDownloading, logText: "while-download")
    }

    private func keepAwake(minutes: Int, choice: AwakeChoice) {
        startKeepAwake(.until(Date().addingTimeInterval(TimeInterval(minutes * 60))), choice: choice,
                       logText: "minutes=\(minutes)")
    }


    // MARK: Menu actions that may open a dialog

    // They run after the menu click has finished (the status item gives its menu back first),
    // so a right-click on the icon still locks while one of their dialogs is open.

    @objc private func pauseCustom() {
        DispatchQueue.main.async { [weak self] in self?.pauseCustomNow() }
    }

    @objc private func keepAwakeUntilTime() {
        DispatchQueue.main.async { [weak self] in self?.keepAwakeUntilTimeNow() }
    }

    @objc private func keepAwakeCustom() {
        DispatchQueue.main.async { [weak self] in self?.keepAwakeCustomNow() }
    }

    @objc private func keepAwakeWhileDownloading() {
        DispatchQueue.main.async { [weak self] in self?.keepAwakeWhileDownloadingNow() }
    }

    @objc private func keepAwakeIndefinitely() {
        DispatchQueue.main.async { [weak self] in self?.keepAwakeIndefinitelyNow() }
    }

    @objc private func keepAwakeFromMenu(_ sender: NSMenuItem) {
        DispatchQueue.main.async { [weak self] in self?.keepAwakeFromMenuNow(sender) }
    }

    @objc private func keepAwakeWhileApp(_ sender: NSMenuItem) {
        DispatchQueue.main.async { [weak self] in self?.keepAwakeWhileAppNow(sender) }
    }

    @objc private func turnOffKeepAwake() {
        endKeepAwake(.turnedOff)
        refreshIconAfterMenu()
    }

    // (keepAwakeOptionsObserver refreshes after either change, from here or from Settings.)
    @objc private func toggleAllowDisplaySleep() {
        settings.keepAwakeAllowDisplaySleep.toggle()
    }

    @objc private func toggleStopOnLowBattery() {
        settings.keepAwakeStopOnLowBattery.toggle()
    }

    /// After a menu action: the refresh can run pmset (lid-closed mode) for seconds, so it
    /// waits until the status item has its menu back (as the dialog actions do).
    private func refreshIconAfterMenu() {
        DispatchQueue.main.async { [weak self] in self?.refreshIcon() }
    }

    // MARK: Settings window

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    private func openSettings() {
        guard lockController.state == .unlocked else { return }
        settingsModel.refreshPermissions()
        // Open where the missing setup step is, so it's never hidden on another page.
        if lockController.record == nil {
            settingsModel.page = .unlock
        } else if !Permissions.allGranted {
            settingsModel.page = .permissions
        }
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings,
                                                                  model: settingsModel))
            let window = NSWindow(contentViewController: host)
            window.title = "\(Config.appName) Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                   object: window, queue: .main) { [weak self] _ in
                self?.releasePasswordBoxFocus()
                OwnerCheck.cancel(for: .settings)   // also closes Apple's panel Settings opened
                if self?.howToAfterSettings == true {
                    self?.howToAfterSettings = false
                    DispatchQueue.main.async { self?.showHowToOnFirstStart() }
                }
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
        settingsModel.refreshRunningApps()
        showStatusLines()   // (Keep Awake's status shows at once, not a second later.)
    }

    // MARK: How to use, updates

    @objc private func openHowTo() {
        guard lockController.state == .unlocked else { return }
        if howToWindow == nil {
            let view = HowToView(onClose: { [weak self] in self?.howToWindow?.close() })
            let window = makeWindow(title: "How to Use \(Config.appName)", root: view)
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                   object: window, queue: .main) { _ in
                UserDefaults.standard.set(true, forKey: SettingsKeys.howToShown)
            }
            howToWindow = window
        }
        show(howToWindow)
    }

    @objc private func openUpdates() {
        guard lockController.state == .unlocked else { return }
        updateModel.copied = false
        // Opening the window is the owner asking to check (the only time Lockjaw goes online);
        // a download in progress or a checked update waiting is kept.
        switch updateModel.stage {
        case .downloading, .ready: break
        default: updateModel.check()
        }
        if updateWindow == nil {
            updateModel.onRestartToUpdate = { [weak self] app, version in self?.restartToUpdate(with: app, version: version) }
            updateWindow = makeWindow(title: "\(Config.appName) Updates", root: UpdateView(model: updateModel))
        }
        show(updateWindow)
    }

    /// Restart to Update: quitting needs the owner, as always; once approved, the swap
    /// starts and Lockjaw quits (see approveQuit).
    private func restartToUpdate(with app: URL, version: String) {
        guard lockController.state == .unlocked else { return }
        log.notice("update.restart requested")
        pendingUpdate = (app, version)
        askToQuit()
    }

    /// At start, after a Restart to Update: if the new version didn't come up (the swap failed
    /// and the old app was put back), say so instead of leaving the owner thinking it worked.
    private func reportUpdateResult() {
        guard let result = Updater.takeInstallResult() else { return }
        guard !result.applied else {
            log.notice("update.install applied version=\(result.expected, privacy: .public)")
            return
        }
        log.error("update.install not-applied expected=\(result.expected, privacy: .public)")
        let alert = NSAlert()
        alert.messageText = "The update didn't finish"
        alert.informativeText = "\(Config.appName) \(result.expected) couldn't be put in place, so you're still on \(Updater.currentVersion) with your settings as they were. Try again from Check for Updates, or use the install command shown there."
        runDialog(alert)
    }

    /// The first start shows "How to use" once; it counts as seen when its window closes.
    private func showHowToOnFirstStart() {
        guard !UserDefaults.standard.bool(forKey: SettingsKeys.howToShown) else { return }
        openHowTo()
    }

    private func makeWindow<Content: View>(title: String, root: Content) -> NSWindow {
        let window = NSWindow(contentViewController: NSHostingController(rootView: root))
        window.title = title
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
        window.center()
        return window
    }

    private func show(_ window: NSWindow?) {
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    private func releasePasswordBoxFocus() {
        settingsWindow?.makeFirstResponder(nil)
        quitWindow?.makeFirstResponder(nil)
    }

    // MARK: Quitting needs the password

    /// Quit from the menu is a plain quit: an update waiting on Restart to Update is not armed.
    @objc private func quitFromMenu() {
        pendingUpdate = nil
        askToQuit()
    }

    private func askToQuit() {
        guard lockController.state == .unlocked else {
            log.notice("quit.refused reason=locked")
            return
        }
        guard lockController.record != nil else {
            // No password set yet: there is nothing to protect.
            approveQuit()
            return
        }
        quitModel.reset()
        if quitWindow == nil {
            quitModel.record = { [weak self] in self?.lockController.record }
            quitModel.onApproved = { [weak self] in self?.approveQuit() }
            quitModel.onCancel = { [weak self] in self?.quitWindow?.close() }
            let window = NSWindow(contentViewController: NSHostingController(
                rootView: QuitView(model: quitModel)))
            window.title = "Quit \(Config.appName)"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                   object: window, queue: .main) { [weak self] _ in
                self?.quitWindow?.makeFirstResponder(nil)
                // Closing (or Cancel) ends the attempt: no late Touch ID quits the app, and the
                // typed keys don't stay in memory.
                OwnerCheck.cancel(for: .quit)
                self?.quitModel.reset()
                // Closed without approving: no update waits on a later quit.
                if self?.quitApproved == false { self?.pendingUpdate = nil }
            }
            quitWindow = window
        }
        quitWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        quitWindow?.makeKeyAndOrderFront(nil)
    }

    private func approveQuit() {
        // A kill signal's put-back is already running (this approval came in during its wait):
        // it ends the app itself once everything is back; an update isn't started then.
        guard !quitPutBackStarted else { return }
        guard lockController.state == .unlocked else {
            log.notice("quit.refused reason=locked")
            return
        }
        if let update = pendingUpdate {
            pendingUpdate = nil
            guard Updater.installOnQuit(stagedApp: update.app, version: update.version) else {
                quitWindow?.close()
                updateModel.installFailed()
                show(updateWindow)
                return
            }
            updateStarted = true
            // It opens again in seconds: putting lid settings back mustn't sleep a shut Mac.
            lidKeeper.noSleepOnQuit()
        }
        quitApproved = true
        releasePasswordBoxFocus()
        NSApp.terminate(nil)
    }

    /// `kill`/`killall` (SIGTERM), Ctrl+C (SIGINT) or a closed terminal (SIGHUP) skip the
    /// normal quit, so lid-close sleep, Low Power Mode and the brightness are put back here
    /// before the app ends. (It still quits: these are the escape hatch for a stuck lock.)
    private func watchQuitSignals() {
        for number in [SIGTERM, SIGINT, SIGHUP] {
            signal(number, SIG_IGN)
            // Heard on a background queue, so it works even while the main thread is busy; the
            // putting-back runs on main, and a watchdog ends the app if that can't happen in time.
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global(qos: .userInitiated))
            source.setEventHandler { [weak self] in
                log.notice("quit.signal number=\(number, privacy: .public)")
                DispatchQueue.global().asyncAfter(deadline: .now() + Config.quitSignalGraceSeconds) {
                    log.error("quit.signal watchdog")
                    _exit(0)
                }
                // Not DispatchQueue.main: a main-queue block already running (a dialog opened from
                // one, a refresh waiting on pmset) would hold it back until the watchdog ends the
                // app with sleep still off. A run-loop block in common modes also runs inside
                // those nested waits and modal dialogs.
                let main = CFRunLoopGetMain()
                CFRunLoopPerformBlock(main, CFRunLoopMode.commonModes.rawValue) {
                    // Once: a second signal (or one during a normal quit's put-back) leaves the
                    // running put-back to finish rather than starting another inside it.
                    guard let self, !self.quitPutBackStarted else { return }
                    self.quitPutBackStarted = true
                    self.lockController.releaseInputForQuit()   // the keyboard first: it's the escape hatch
                    self.lidKeeper.restoreAll(stopping: true)
                    exit(0)
                }
                CFRunLoopWakeUp(main)
            }
            source.resume()
            quitSignalSources.append(source)
        }
    }

    /// Quitting always gives lid-close sleep and Low Power Mode back to macOS.
    func applicationWillTerminate(_ notification: Notification) {
        guard didStart, !quitPutBackStarted else { return }
        quitPutBackStarted = true
        lockController.releaseInputForQuit()   // (a logout or restart can come while locked)
        lidKeeper.restoreAll(stopping: true)
        // A downloaded update nobody restarted for isn't kept in the temp folder.
        if !updateStarted { updateModel.discardStaged() }
    }

    /// Any other quit request (a script, "Quit" from another app) opens the password
    /// window instead. Logging out, restarting and shutting down are always allowed.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        // A kill signal's put-back is already running (this came from inside its wait): it
        // ends the app itself once everything is back.
        if quitPutBackStarted { return .terminateCancel }
        if isSystemQuit() {
            lidKeeper.systemIsQuitting()
            return .terminateNow
        }
        if quitApproved || lockController.record == nil { return .terminateNow }
        // While locked, never open a window: its password box would turn on secure typing,
        // which hides key presses from the lock. Scripts can't quit a locked Mac's lock.
        if lockController.state == .locked {
            log.notice("quit.refused reason=locked")
            return .terminateCancel
        }
        log.notice("quit.refused reason=no-password")
        DispatchQueue.main.async { [weak self] in self?.askToQuit() }
        return .terminateCancel
    }

    private func isSystemQuit() -> Bool {
        guard let event = NSAppleEventManager.shared().currentAppleEvent else { return false }
        return event.attributeDescriptor(forKeyword: AEKeyword(kAEQuitReason)) != nil
    }

    func applicationDidResignActive(_ notification: Notification) {
        // Never leave secure typing on for the whole Mac while you work in another app.
        releasePasswordBoxFocus()
    }

    private func anotherCopyIsRunning() -> Bool {
        let mine = ProcessInfo.processInfo.processIdentifier
        return NSRunningApplication.runningApplications(withBundleIdentifier: Config.bundleID)
            .contains { $0.processIdentifier != mine }
    }

    private func oldVersionIsRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: Config.legacyBundleID).isEmpty
    }
}
