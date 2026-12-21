import ServiceManagement

/// "Open Lockjaw when I log in", through macOS's own login items (System Settings →
/// General → Login Items), so the owner can see and change it there too.
enum LoginItem {
    static var isOn: Bool { SMAppService.mainApp.status == .enabled }

    /// macOS wants the owner to allow it in System Settings → General → Login Items.
    static var needsApproval: Bool { SMAppService.mainApp.status == .requiresApproval }

    static func openApprovalSettings() {
        SMAppService.openSystemSettingsLoginItems()
    }

    /// Turns it on or off; returns what macOS reports afterwards.
    @discardableResult
    static func set(_ on: Bool) -> Bool {
        do {
            if on {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            log.notice("loginitem.set on=\(on, privacy: .public)")
        } catch {
            log.error("loginitem.failed on=\(on, privacy: .public) code=\((error as NSError).code, privacy: .public)")
        }
        return isOn
    }
}
