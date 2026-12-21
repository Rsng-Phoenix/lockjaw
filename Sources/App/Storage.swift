import Foundation
import os
import Security

let log = Logger(subsystem: Config.bundleID, category: "keylock")

/// The password hash lives in the login Keychain, never in a plain file.
enum PasswordStore {
    private static var baseQuery: [String: Any] {
        [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Config.keychainService,
            kSecAttrAccount as String: Config.keychainAccount,
        ]
    }

    static func load() -> PasswordRecord? {
        var query = baseQuery
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else {
            if status != errSecItemNotFound {
                log.error("keychain.load.failed status=\(status, privacy: .public)")
            }
            return nil
        }
        return try? JSONDecoder().decode(PasswordRecord.self, from: data)
    }

    static func save(_ record: PasswordRecord) throws {
        let data = try JSONEncoder().encode(record)
        SecItemDelete(baseQuery as CFDictionary)
        var item = baseQuery
        item[kSecValueData as String] = data
        item[kSecAttrLabel as String] = "KeyLock password (hash only)"
        let status = SecItemAdd(item as CFDictionary, nil)
        guard status == errSecSuccess else {
            log.error("keychain.save.failed status=\(status, privacy: .public)")
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }
}

/// The settings the owner changes. Stored in the app's own preferences.
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private enum Key {
        static let autoLock = "autoLock"
        static let idleSeconds = "idleSeconds"
        /// Older builds stored minutes; read once to carry the choice over.
        static let legacyIdleMinutes = "idleMinutes"
        static let surpriseEnabled = "surpriseEnabled"
        static let surpriseText = "surpriseText"
    }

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

    @Published var surpriseEnabled: Bool {
        didSet { UserDefaults.standard.set(surpriseEnabled, forKey: Key.surpriseEnabled) }
    }

    /// Empty means the default text (see SurpriseText.display).
    @Published var surpriseText: String {
        didSet { UserDefaults.standard.set(surpriseText, forKey: Key.surpriseText) }
    }

    private init() {
        let defaults = UserDefaults.standard
        defaults.register(defaults: [Key.autoLock: true,
                                     Key.surpriseEnabled: true,
                                     Key.surpriseText: Config.defaultSurpriseText])
        autoLock = defaults.bool(forKey: Key.autoLock)
        if defaults.object(forKey: Key.idleSeconds) != nil {
            idleSeconds = IdleTime.clamp(defaults.integer(forKey: Key.idleSeconds))
        } else if defaults.object(forKey: Key.legacyIdleMinutes) != nil {
            idleSeconds = IdleTime.clamp(defaults.integer(forKey: Key.legacyIdleMinutes) * 60)
        } else {
            idleSeconds = Config.defaultIdleSeconds
        }
        surpriseEnabled = defaults.bool(forKey: Key.surpriseEnabled)
        surpriseText = defaults.string(forKey: Key.surpriseText) ?? Config.defaultSurpriseText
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
