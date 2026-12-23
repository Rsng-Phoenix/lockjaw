import Foundation
import os
import Security

let log = Logger(subsystem: Config.bundleID, category: "app")

/// The password hash (salted PBKDF2, never the password) lives in a private file only the
/// owner's account can read. The Keychain was used before; it asked again after every
/// update, because macOS ties an item to the exact build that made it.
enum PasswordStore {
    /// Reading a Keychain item from an earlier build (moved once, see LegacyMigration).
    enum LoadResult {
        case found(PasswordRecord)
        case missing
        /// macOS asked the owner and they said no (or the item could not be read).
        case refused(OSStatus)
    }

    static var fileURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory,
                                               in: .userDomainMask)[0]
        return support.appendingPathComponent(Config.appName, isDirectory: true)
            .appendingPathComponent(Config.passwordFileName)
    }

    static func load() -> PasswordRecord? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        do {
            return try JSONDecoder().decode(PasswordRecord.self, from: data)
        } catch {
            log.error("password.load.failed reason=unreadable-file")
            return nil
        }
    }

    static var exists: Bool { FileManager.default.fileExists(atPath: fileURL.path) }

    static func save(_ record: PasswordRecord) throws {
        let data = try JSONEncoder().encode(record)
        let folder = fileURL.deletingLastPathComponent()
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true,
                                    attributes: [.posixPermissions: 0o700])
        try data.write(to: fileURL, options: [.atomic])
        try manager.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
        UserDefaults.standard.set(true, forKey: SettingsKeys.passwordMovedToFile)
    }

    /// An earlier build's Keychain item. May show macOS's "allow access" prompt once.
    static func readKeychain(service: String) -> LoadResult {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: Config.keychainAccount,
        ]
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        if status == errSecItemNotFound { return .missing }
        guard status == errSecSuccess, let data = result as? Data,
              let record = try? JSONDecoder().decode(PasswordRecord.self, from: data) else {
            log.error("keychain.load.failed service=\(service, privacy: .public) status=\(status, privacy: .public)")
            return .refused(status)
        }
        return .found(record)
    }
}

/// The settings the owner changes. Stored in the app's own preferences.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private typealias Key = SettingsKeys

    @Published var autoLock: Bool {
        didSet { UserDefaults.standard.set(autoLock, forKey: Key.autoLock) }
    }

    /// Seconds without real keyboard or trackpad use before locking.
    @Published var idleSeconds: Int {
        didSet {
            let clamped = IdleTime.clamp(idleSeconds)
            if clamped != idleSeconds { idleSeconds = clamped; return }
            UserDefaults.standard.set(idleSeconds, forKey: Key.idleSeconds)
        }
    }

    /// When off, moving the mouse does not keep the Mac unlocked; only keys, clicks,
    /// scrolling and dragging do.
    @Published var mouseMovementCounts: Bool {
        didSet { UserDefaults.standard.set(mouseMovementCounts, forKey: Key.mouseMovementCounts) }
    }

    /// The small lock next to the pointer when a real click is blocked while locked.
    @Published var showClickSign: Bool {
        didSet { UserDefaults.standard.set(showClickSign, forKey: Key.showClickSign) }
    }

    /// The small glowing lock in the top-right corner while locked.
    @Published var showCornerLock: Bool {
        didSet { UserDefaults.standard.set(showCornerLock, forKey: Key.showCornerLock) }
    }

    @Published var surpriseEnabled: Bool {
        didSet { UserDefaults.standard.set(surpriseEnabled, forKey: Key.surpriseEnabled) }
    }

    /// Empty means the default text (see SurpriseText.display).
    @Published var surpriseText: String {
        didSet { UserDefaults.standard.set(surpriseText, forKey: Key.surpriseText) }
    }

    /// Only the picked apps in the fake search (otherwise every installed app).
    @Published var surpriseOnlyChosen: Bool {
        didSet { UserDefaults.standard.set(surpriseOnlyChosen, forKey: Key.surpriseOnlyChosen) }
    }

    @Published var surpriseChosenApps: [String] {
        didSet { UserDefaults.standard.set(surpriseChosenApps, forKey: Key.surpriseChosenApps) }
    }

    @Published var surpriseExtraNames: [String] {
        didSet { UserDefaults.standard.set(surpriseExtraNames, forKey: Key.surpriseExtraNames) }
    }

    /// While locked, how much of the Mac stays awake (see LockedAwakeMode).
    @Published var lockedAwakeMode: LockedAwakeMode {
        didSet { UserDefaults.standard.set(lockedAwakeMode.rawValue, forKey: Key.lockedAwakeMode) }
    }

    /// Keep Awake (menu): let the display turn off while the Mac stays awake.
    @Published var keepAwakeAllowDisplaySleep: Bool {
        didSet { UserDefaults.standard.set(keepAwakeAllowDisplaySleep, forKey: Key.keepAwakeAllowDisplaySleep) }
    }

    /// Keep Awake: on battery below keepAwakeLowBatteryPercent, end a session and pause the
    /// while-locked keep-awake.
    @Published var keepAwakeStopOnLowBattery: Bool {
        didSet { UserDefaults.standard.set(keepAwakeStopOnLowBattery, forKey: Key.keepAwakeStopOnLowBattery) }
    }

    /// The battery level (percent) below which keeping awake stops.
    @Published var keepAwakeLowBatteryPercent: Int {
        didSet { UserDefaults.standard.set(keepAwakeLowBatteryPercent, forKey: Key.keepAwakeLowBatteryPercent) }
    }

    @Published var lidAwakeOnCharger: Bool {
        didSet { UserDefaults.standard.set(lidAwakeOnCharger, forKey: Key.lidAwakeOnCharger) }
    }
    @Published var lidAwakeOnBattery: Bool {
        didSet { UserDefaults.standard.set(lidAwakeOnBattery, forKey: Key.lidAwakeOnBattery) }
    }
    @Published var lidDimScreen: Bool {
        didSet { UserDefaults.standard.set(lidDimScreen, forKey: Key.lidDimScreen) }
    }
    @Published var heatSlowDown: Bool {
        didSet { UserDefaults.standard.set(heatSlowDown, forKey: Key.heatSlowDown) }
    }
    @Published var heatSleep: Bool {
        didSet { UserDefaults.standard.set(heatSleep, forKey: Key.heatSleep) }
    }
    @Published var heatSleepOnCharger: Bool {
        didSet { UserDefaults.standard.set(heatSleepOnCharger, forKey: Key.heatSleepOnCharger) }
    }
    @Published var coverWhileLocked: Bool {
        didSet { UserDefaults.standard.set(coverWhileLocked, forKey: Key.coverWhileLocked) }
    }
    @Published var coverBlack: Bool {
        didSet { UserDefaults.standard.set(coverBlack, forKey: Key.coverBlack) }
    }
    /// The words on the cover (empty: none).
    @Published var coverText: String {
        didSet { UserDefaults.standard.set(coverText, forKey: Key.coverText) }
    }
    @Published var lockAnimation: LockAnimationStyle {
        didSet { UserDefaults.standard.set(lockAnimation.rawValue, forKey: Key.lockAnimation) }
    }
    @Published var iconAnimation: IconAnimationStyle {
        didSet { UserDefaults.standard.set(iconAnimation.rawValue, forKey: Key.iconAnimation) }
    }
    /// Black cover: seconds without real input before the screen turns fully off (0 = never).
    @Published var blackoutDelaySeconds: Int {
        didSet { UserDefaults.standard.set(blackoutDelaySeconds, forKey: Key.blackoutDelaySeconds) }
    }

    var lidSwitches: LidSwitches {
        LidSwitches(stayAwakeOnCharger: lidAwakeOnCharger, stayAwakeOnBattery: lidAwakeOnBattery,
                    slowDownWhenHot: heatSlowDown, sleepWhenHot: heatSleep,
                    sleepWhenHotOnCharger: heatSleepOnCharger)
    }

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [Key.autoLock: true,
                                     Key.mouseMovementCounts: true,
                                     Key.showClickSign: true,
                                     Key.showCornerLock: true,
                                     Key.surpriseEnabled: Config.defaultSurpriseEnabled,
                                     Key.surpriseText: Config.defaultSurpriseText,
                                     Key.lockedAwakeMode: Config.defaultLockedAwakeMode.rawValue,
                                     Key.keepAwakeStopOnLowBattery: Config.defaultKeepAwakeStopOnLowBattery,
                                     Key.keepAwakeLowBatteryPercent: Config.keepAwakeLowBatteryPercent,
                                     // Lid-closed mode off, heat protection on (checked).
                                     Key.lidAwakeOnCharger: LidSwitches.defaults.stayAwakeOnCharger,
                                     Key.lidAwakeOnBattery: LidSwitches.defaults.stayAwakeOnBattery,
                                     Key.lidDimScreen: Config.defaultLidDimScreen,
                                     Key.heatSlowDown: LidSwitches.defaults.slowDownWhenHot,
                                     Key.heatSleep: LidSwitches.defaults.sleepWhenHot,
                                     Key.heatSleepOnCharger: LidSwitches.defaults.sleepWhenHotOnCharger,
                                     Key.coverWhileLocked: Config.defaultCoverWhileLocked,
                                     Key.coverBlack: Config.defaultCoverBlack,
                                     Key.keepAwakeAllowDisplaySleep: Config.defaultKeepAwakeAllowDisplaySleep])
        autoLock = defaults.bool(forKey: Key.autoLock)
        if defaults.object(forKey: Key.idleSeconds) != nil {
            idleSeconds = IdleTime.clamp(defaults.integer(forKey: Key.idleSeconds))
        } else if defaults.object(forKey: Key.legacyIdleMinutes) != nil {
            idleSeconds = IdleTime.clamp(defaults.integer(forKey: Key.legacyIdleMinutes) * 60)
        } else {
            idleSeconds = Config.defaultIdleSeconds
        }
        mouseMovementCounts = defaults.bool(forKey: Key.mouseMovementCounts)
        showClickSign = defaults.bool(forKey: Key.showClickSign)
        showCornerLock = defaults.bool(forKey: Key.showCornerLock)
        surpriseEnabled = defaults.bool(forKey: Key.surpriseEnabled)
        surpriseText = defaults.string(forKey: Key.surpriseText) ?? Config.defaultSurpriseText
        surpriseOnlyChosen = defaults.bool(forKey: Key.surpriseOnlyChosen)
        surpriseChosenApps = defaults.stringArray(forKey: Key.surpriseChosenApps) ?? []
        surpriseExtraNames = defaults.stringArray(forKey: Key.surpriseExtraNames) ?? []
        lockedAwakeMode = LockedAwakeMode(rawValue: defaults.string(forKey: Key.lockedAwakeMode) ?? "")
            ?? Config.defaultLockedAwakeMode
        keepAwakeAllowDisplaySleep = defaults.bool(forKey: Key.keepAwakeAllowDisplaySleep)
        keepAwakeStopOnLowBattery = defaults.bool(forKey: Key.keepAwakeStopOnLowBattery)
        lidAwakeOnCharger = defaults.bool(forKey: Key.lidAwakeOnCharger)
        lidAwakeOnBattery = defaults.bool(forKey: Key.lidAwakeOnBattery)
        lidDimScreen = defaults.bool(forKey: Key.lidDimScreen)
        heatSlowDown = defaults.bool(forKey: Key.heatSlowDown)
        heatSleep = defaults.bool(forKey: Key.heatSleep)
        heatSleepOnCharger = defaults.bool(forKey: Key.heatSleepOnCharger)
        coverWhileLocked = defaults.bool(forKey: Key.coverWhileLocked)
        coverBlack = defaults.bool(forKey: Key.coverBlack)
        coverText = CoverText.cleaned(defaults.string(forKey: Key.coverText) ?? Config.coverText)
        lockAnimation = LockAnimationStyle.stored(defaults.string(forKey: Key.lockAnimation))
        iconAnimation = IconAnimationStyle.stored(defaults.string(forKey: Key.iconAnimation))
        blackoutDelaySeconds = BlackoutRules.delay(stored: defaults.object(forKey: Key.blackoutDelaySeconds) as? Int)
        let percent = defaults.integer(forKey: Key.keepAwakeLowBatteryPercent)
        keepAwakeLowBatteryPercent = Config.keepAwakeLowBatteryChoices.contains(percent)
            ? percent : Config.keepAwakeLowBatteryPercent
    }

    /// The wait before auto-lock, or nil when auto-lock is off.
    var autoLockAfter: TimeInterval? {
        autoLock ? TimeInterval(idleSeconds) : nil
    }
}

/// Reads `--safety-unlock-after <seconds>` (a testing aid; never on by default).
enum LaunchOptions {
    static func safetyUnlockSeconds(_ arguments: [String] = CommandLine.arguments) -> TimeInterval? {
        guard let index = arguments.firstIndex(of: Config.safetyUnlockArgument),
              index + 1 < arguments.count,
              let seconds = Int(arguments[index + 1]),
              Config.safetyUnlockRange.contains(seconds) else { return nil }
        return TimeInterval(seconds)
    }
}
