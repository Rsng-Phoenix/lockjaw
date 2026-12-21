import AppKit
import SwiftUI

/// Menu bar icon, Settings window and wiring between the lock and the idle timer.
final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem?
    private let lockController = LockController()
    private let idleWatcher = IdleWatcher()
    private let settings = AppSettings.shared
    private lazy var settingsModel = SettingsModel(passwordIsSet: lockController.record != nil)
    private var settingsWindow: NSWindow?
    private var secureTypingTimer: Timer?
    private var currentSymbol = ""

    private let statusLine = NSMenuItem(title: "", action: nil, keyEquivalent: "")
    private lazy var lockItem = NSMenuItem(title: "Lock Now", action: #selector(lockFromMenu),
                                           keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        guard !anotherCopyIsRunning() else {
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

        idleWatcher.idleLimit = { [weak self] in
            guard let self, self.lockController.state == .unlocked,
                  self.lockController.canLock else { return nil }
            return self.settings.autoLockAfter
        }
        idleWatcher.onIdle = { [weak self] in self?.lockNow(fromIdle: true) }
        idleWatcher.start()

        setUpStatusItem()
        // While locked, warn in the menu bar if another app's secure typing hides keys from us.
        secureTypingTimer = Timer.scheduledTimer(withTimeInterval: Config.idleCheckSeconds,
                                                 repeats: true) { [weak self] _ in self?.refreshIcon() }

        if CommandLine.arguments.contains(Config.previewArgument) {
            lockController.preview()
            return
        }
        if !Permissions.allGranted { Permissions.requestMissing() }
        if lockController.record == nil || !Permissions.accessibility { openSettings() }
    }

    // MARK: Locking

    private func lockNow(fromIdle: Bool) {
        // A focused password box in Settings turns on secure typing, which would hide
        // keys from the lock. Drop its focus (that switches secure typing off), then close.
        releasePasswordBoxFocus()
        settingsWindow?.close()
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
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        let menu = NSMenu()
        menu.delegate = self
        statusLine.isEnabled = false
        menu.addItem(statusLine)
        menu.addItem(.separator())
        lockItem.target = self
        menu.addItem(lockItem)
        menu.addItem(.separator())
        let settingsItem = NSMenuItem(title: "Settings…", action: #selector(openSettingsFromMenu),
                                      keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)
        menu.addItem(NSMenuItem(title: "Quit KeyLock", action: #selector(NSApplication.terminate(_:)),
                                keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
        refreshIcon()
    }

    func menuWillOpen(_ menu: NSMenu) {
        statusLine.title = statusText()
        lockItem.isEnabled = lockController.canLock && lockController.state == .unlocked
    }

    private func statusText() -> String {
        if lockController.record == nil { return "Set a password to start" }
        if !Permissions.accessibility { return "Needs Accessibility permission" }
        if lockController.state == .locked { return "Locked" }
        if settings.autoLock {
            return "Unlocked · locks after \(IdleTime.describe(settings.idleSeconds)) away"
        }
        return "Unlocked · auto-lock off"
    }

    private func refreshIcon() {
        let symbol: String
        switch lockController.state {
        case .locked:
            symbol = Permissions.secureTypingIsOn ? "lock.trianglebadge.exclamationmark" : "lock.fill"
        case .unlocked:
            symbol = "lock.open"
        }
        guard let button = statusItem?.button, symbol != currentSymbol else { return }
        let image = NSImage(systemSymbolName: symbol, accessibilityDescription: "KeyLock")
        image?.isTemplate = true
        button.image = image
        currentSymbol = symbol
    }

    // MARK: Settings window

    @objc private func openSettingsFromMenu() {
        openSettings()
    }

    private func openSettings() {
        settingsModel.refreshPermissions()
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView(settings: settings,
                                                                  model: settingsModel))
            let window = NSWindow(contentViewController: host)
            window.title = "KeyLock Settings"
            window.styleMask = [.titled, .closable]
            window.isReleasedWhenClosed = false
            window.center()
            settingsWindow = window
            NotificationCenter.default.addObserver(forName: NSWindow.willCloseNotification,
                                                   object: window, queue: .main) { [weak self] _ in
                self?.releasePasswordBoxFocus()
            }
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func releasePasswordBoxFocus() {
        settingsWindow?.makeFirstResponder(nil)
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
}
