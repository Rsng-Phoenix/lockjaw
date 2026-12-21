import AppKit
import ApplicationServices
import Carbon

/// The two macOS permissions Lockjaw needs:
/// Accessibility (to block keys and clicks) and Input Monitoring (to notice you are away).
enum Permissions {
    static var accessibility: Bool { AXIsProcessTrusted() }
    static var inputMonitoring: Bool { CGPreflightListenEventAccess() }
    static var allGranted: Bool { accessibility && inputMonitoring }

    /// Shows the macOS prompts for whatever is still missing.
    static func requestMissing() {
        if !accessibility {
            let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
            _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
        }
        if !inputMonitoring {
            _ = CGRequestListenEventAccess()
        }
    }

    static func openAccessibilitySettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
    }

    static func openInputMonitoringSettings() {
        open("x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
    }

    /// When another app turns on "secure typing" (a focused password box, or Terminal's
    /// Secure Keyboard Entry), macOS hides key presses from every app, Lockjaw included.
    static var secureTypingIsOn: Bool { IsSecureEventInputEnabled() }

    private static func open(_ address: String) {
        guard let url = URL(string: address) else { return }
        NSWorkspace.shared.open(url)
    }
}
