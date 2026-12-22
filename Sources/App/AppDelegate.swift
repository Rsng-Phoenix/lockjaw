import AppKit
import Carbon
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
    private var secureTypingTimer: Timer?
    private var currentIcon: MenuBarIcon.Kind?

    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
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
    private var howToWindow: NSWindow?
    /// First start without a password: show the guide once Settings is closed.
    private var howToAfterSettings = false
    private var updateWindow: NSWindow?
    private let updateModel = UpdateModel()
    private lazy var quitItem = NSMenuItem(title: "Quit \(Config.appName)…",
                                           action: #selector(askToQuit), keyEquivalent: "q")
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
        lockController.record = PasswordStore.load()
        lockController.appCatalog.load()
        lockController.safetyUnlockAfter = LaunchOptions.safetyUnlockSeconds()
        lockController.onStateChange = { [weak self] _ in
            self?.refreshIcon()
            self?.idleWatcher.markActive()
        }

        settingsModel.onPasswordSaved = { [weak self] record in self?.lockController.record = record }
        settingsModel.onLockNow = { [weak self] in self?.lockNow(fromIdle: false) }
        settingsModel.installedAppNames = { [weak self] in self?.lockController.appCatalog.installedNames ?? [] }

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

        setUpStatusItem()
        // While locked, warn in the menu bar if another app's secure typing hides keys from us.
        secureTypingTimer = Timer.scheduledTimer(withTimeInterval: Config.idleCheckSeconds,
                                                 repeats: true) { [weak self] _ in self?.refreshIcon() }

        if CommandLine.arguments.contains(Config.previewArgument) {
            lockController.preview()
            return
        }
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
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        lockItem.target = self
        menu.addItem(lockItem)
        pauseItem.submenu = pauseMenu()
        menu.addItem(pauseItem)
        resumeItem.target = self
        menu.addItem(resumeItem)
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
        item.button?.toolTip = "\(Config.appName): click for the menu, right-click to lock now"
        statusItem = item
        refreshIcon()
    }

    @objc private func statusIconClicked() {
        guard let event = NSApp.currentEvent else { return }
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

    func menuWillOpen(_ menu: NSMenu) {
        statusLine.title = statusText()
        lockItem.isEnabled = lockController.canLock && lockController.state == .unlocked
        pauseItem.isHidden = autoLockPaused
        resumeItem.isHidden = !autoLockPaused
        pauseItem.isEnabled = lockController.state == .unlocked && settings.autoLock
        resumeItem.isEnabled = lockController.state == .unlocked
        // Their windows hold password boxes, whose secure typing would hide keys from the
        // lock; a remote or scripted click can still open this menu while locked.
        settingsItem.isEnabled = lockController.state == .unlocked
        quitItem.isEnabled = lockController.state == .unlocked
        howToItem.isEnabled = lockController.state == .unlocked
        updateItem.isEnabled = lockController.state == .unlocked
    }

    private func statusText() -> String {
        if lockController.record == nil { return "Set a password to start" }
        if !Permissions.accessibility { return "Needs Accessibility permission" }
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
        let kind: MenuBarIcon.Kind
        switch lockController.state {
        case .locked: kind = Permissions.secureTypingIsOn ? .lockedWarning : .locked
        case .unlocked: kind = autoLockPaused && settings.autoLock ? .paused : .unlocked
        }
        if pausedUntil != nil, !autoLockPaused {
            pausedUntil = nil   // the pause ran out: auto-lock counts again from now on
            log.notice("pause.ended reason=time-up")
        }
        guard let button = statusItem?.button, kind != currentIcon else { return }
        button.image = MenuBarIcon.image(kind)
        currentIcon = kind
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
        refreshIcon()
    }

    @objc private func pauseCustom() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "Pause auto-lock for how long?"
        alert.informativeText = "Minutes, from 1 to \(Config.pauseMaxMinutes) (\(IdleTime.describe(Config.pauseMaxMinutes * 60))). Right-click the menu bar icon still locks at once."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 120, height: 24))
        field.placeholderString = "minutes"
        alert.accessoryView = field
        alert.addButton(withTitle: "Pause")
        alert.addButton(withTitle: "Cancel")
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        guard let minutes = Pause.minutes(fromTyped: field.stringValue) else {
            let error = NSAlert()
            error.messageText = "Not paused"
            error.informativeText = "Type a whole number of minutes from 1 to \(Config.pauseMaxMinutes)."
            error.runModal()
            return
        }
        pause(minutes: minutes)
    }

    private func pause(minutes: Int) {
        pausedUntil = Date().addingTimeInterval(TimeInterval(minutes * 60))
        log.notice("pause.started minutes=\(minutes, privacy: .public)")
        refreshIcon()
    }

    @objc private func resumeAutoLock() {
        pausedUntil = nil
        log.notice("pause.ended reason=resumed")
        refreshIcon()
    }

    // MARK: Settings window

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    private func openSettings() {
        guard lockController.state == .unlocked else { return }
        settingsModel.refreshPermissions()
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
        if updateWindow == nil {
            updateWindow = makeWindow(title: "\(Config.appName) Updates", root: UpdateView(model: updateModel))
        }
        show(updateWindow)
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

    @objc private func askToQuit() {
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
            }
            quitWindow = window
        }
        quitWindow?.center()
        NSApp.activate(ignoringOtherApps: true)
        quitWindow?.makeKeyAndOrderFront(nil)
    }

    private func approveQuit() {
        guard lockController.state == .unlocked else {
            log.notice("quit.refused reason=locked")
            return
        }
        quitApproved = true
        releasePasswordBoxFocus()
        NSApp.terminate(nil)
    }

    /// Any other quit request (a script, "Quit" from another app) opens the password
    /// window instead. Logging out, restarting and shutting down are always allowed.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if quitApproved || lockController.record == nil || isSystemQuit() { return .terminateNow }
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
