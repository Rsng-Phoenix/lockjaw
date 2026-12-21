import Foundation

/// The app used to be called "KeyLock" (another app ID). On start, before any setting is
/// read, copy what that app saved: its settings, and its password hash from the Keychain.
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

    private static func copyPasswordHash() {
        let defaults = UserDefaults.standard
        let declined = defaults.bool(forKey: SettingsKeys.legacyPasswordDeclined)
        let newItemExists: Bool
        if case .missing = PasswordStore.read(service: Config.keychainService) {
            newItemExists = false
        } else {
            newItemExists = true   // found, or unreadable: never overwrite it
        }
        guard PasswordMigration.shouldReadOld(declined: declined, newItemExists: newItemExists) else {
            return
        }
        // The old item trusts the old app, so macOS may ask the owner once to allow this.
        let old = PasswordStore.read(service: Config.legacyBundleID)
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
                log.notice("migration.password copied")
            } catch {
                log.error("migration.password save-failed")
            }
        case .nothing:
            return
        case .retryLater:
            log.notice("migration.password retry-later")
        case .markDeclined:
            // Don't ask on every start; Settings opens to set a password instead.
            defaults.set(true, forKey: SettingsKeys.legacyPasswordDeclined)
            log.notice("migration.password declined")
        }
    }
}
