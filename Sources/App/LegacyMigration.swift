import Foundation

/// The app used to be called "KeyLock" (another app ID). On start, before any setting is
/// read, copy what that app saved: its settings, and its password hash from the Keychain
/// (also this app's own earlier Keychain item) into the private password file.
/// Safe to run on every start: it copies only what the new app does not have yet.
enum LegacyMigration {
    static func run() {
        copySettings()
        copyPasswordHash()
    }

    private static func copySettings() {
        let defaults = UserDefaults.standard
        // Persistent domains hold only values really saved, never registered defaults.
        guard let old = defaults.persistentDomain(forName: Config.legacyBundleID) else { return }
        let new = defaults.persistentDomain(forName: Config.bundleID) ?? [:]
        let copy = SettingsMigration.valuesToCopy(old: old, new: new)
        guard !copy.isEmpty else { return }
        for (key, value) in copy { defaults.set(value, forKey: key) }
        log.notice("migration.settings copied=\(copy.count, privacy: .public)")
    }

    /// Moves the password hash into the private file, once: from this app's earlier
    /// Keychain item, or else from the old KeyLock's.
    private static func copyPasswordHash() {
        let defaults = UserDefaults.standard
        if PasswordStore.exists {
            defaults.set(true, forKey: SettingsKeys.passwordMovedToFile)
            return
        }
        guard !defaults.bool(forKey: SettingsKeys.passwordMovedToFile) else { return }
        let declined = defaults.bool(forKey: SettingsKeys.legacyPasswordDeclined)
        // This app's own earlier item is always tried; "declined" was about KeyLock's.
        var sources = [Config.keychainService]
        if PasswordMigration.shouldReadOld(declined: declined, newItemExists: false) {
            sources.append(Config.legacyBundleID)
        }
        for service in sources {
            let old = PasswordStore.readKeychain(service: service)
            let outcome: PasswordMigration.OldItem
            switch old {
            case .found: outcome = .found
            case .missing: outcome = .missing
            case .refused(let status): outcome = .refused(status)
            }
            switch PasswordMigration.step(old: outcome) {
            case .copy:
                guard case .found(let record) = old else { return }
                do {
                    try PasswordStore.save(record)
                    defaults.set(true, forKey: SettingsKeys.passwordMovedToFile)
                    log.notice("migration.password moved from=\(service, privacy: .public)")
                } catch {
                    log.error("migration.password save-failed")
                }
                return
            case .nothing:
                continue   // no item here: try the next source
            case .retryLater:
                log.notice("migration.password retry-later")
                return
            case .markDeclined:
                // Don't ask on every start; Settings opens to set a password instead.
                defaults.set(true, forKey: SettingsKeys.legacyPasswordDeclined)
                log.notice("migration.password declined")
                return
            }
        }
    }
}
