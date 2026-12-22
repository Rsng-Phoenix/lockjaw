import AppKit

/// Dialogs that close by themselves after Config.dialogTimeoutSeconds (as Cancel), so one left
/// open can't hold off auto-lock for long (its timer doesn't run while a dialog is up).
enum Dialog {
    @discardableResult
    static func run(_ alert: NSAlert) -> NSApplication.ModalResponse {
        NSApp.activate(ignoringOtherApps: true)
        return withTimeout(closing: alert.window) { alert.runModal() }
    }

    /// `window` is taken off the screen if the time runs out (an aborted panel may stay up).
    static func withTimeout(closing window: NSWindow,
                            _ run: () -> NSApplication.ModalResponse) -> NSApplication.ModalResponse {
        let timeout = Timer(timeInterval: Config.dialogTimeoutSeconds, repeats: false) { _ in
            log.notice("dialog.closed reason=timeout")
            NSApp.abortModal()
        }
        RunLoop.main.add(timeout, forMode: .modalPanel)
        defer { timeout.invalidate() }
        let response = run()
        if response == .abort { window.orderOut(nil) }
        return response
    }
}
