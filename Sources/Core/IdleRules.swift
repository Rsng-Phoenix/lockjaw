import Foundation

/// Which real input restarts the auto-lock timer.
/// Pausing auto-lock for a while, or until the owner resumes it. Manual locking still works.
enum Pause {
    /// "Until I turn it back on".
    static let untilResumed = Date.distantFuture

    static func isActive(until: Date?, now: Date) -> Bool {
        guard let until else { return false }
        return now < until
    }

    /// A typed number of minutes, if it is a whole number in the allowed range.
    static func minutes(fromTyped text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)),
              (1...Config.pauseMaxMinutes).contains(value) else { return nil }
        return value
    }
}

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
