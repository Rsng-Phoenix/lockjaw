import Foundation

/// Which real input restarts the auto-lock timer.
enum IdleRules {
    /// Always listened to; mouse movement is in the list too, but only counts when the
    /// owner's setting says so (see counts(_:mouseMovementCounts:)).
    static let listenedTypes: [UInt32] = [
        RawEventType.keyDown, RawEventType.flagsChanged, RawEventType.mouseMoved,
        RawEventType.leftMouseDown, RawEventType.rightMouseDown, RawEventType.otherMouseDown,
        RawEventType.leftMouseDragged, RawEventType.rightMouseDragged,
        RawEventType.otherMouseDragged, RawEventType.scrollWheel,
    ]

    static func counts(_ type: UInt32, mouseMovementCounts: Bool) -> Bool {
        guard listenedTypes.contains(type) else { return false }
        return type != RawEventType.mouseMoved || mouseMovementCounts
    }

    /// The types to ask macOS about when the app has no Input Monitoring permission.
    static func countedTypes(mouseMovementCounts: Bool) -> [UInt32] {
        listenedTypes.filter { counts($0, mouseMovementCounts: mouseMovementCounts) }
    }
}
