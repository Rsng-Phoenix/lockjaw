import AppKit

// Before anything reads a setting (AppDelegate creates AppSettings). Not while the old app
// is still running (it may still change its settings; AppDelegate asks to quit it first),
// nor in a second copy of this app, which AppDelegate closes at once.
let me = ProcessInfo.processInfo.processIdentifier
let oldAppRunning = !NSRunningApplication
    .runningApplications(withBundleIdentifier: Config.legacyBundleID).isEmpty
let anotherCopyRunning = NSRunningApplication
    .runningApplications(withBundleIdentifier: Config.bundleID)
    .contains { $0.processIdentifier != me }
if !oldAppRunning && !anotherCopyRunning {
    LegacyMigration.run()
}

let app = NSApplication.shared
let appDelegate = AppDelegate()
app.delegate = appDelegate
app.setActivationPolicy(.accessory)
app.run()
