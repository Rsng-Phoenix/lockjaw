import AppKit

/// Notices when nobody has touched the real keyboard or trackpad for a while.
/// Input posted by agents or remote desktop does not count, so the Mac still locks
/// while an agent is typing on its own. Only listens (never blocks), and never reads
/// which keys were pressed, only that something happened.
final class IdleWatcher {
    /// Seconds of no real input before locking; nil = auto-lock off.
    var idleLimit: () -> TimeInterval? = { nil }
    /// Called when the limit is reached; return value is ignored.
    var onIdle: () -> Void = {}

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var timer: Timer?
    private var lastRealInput = ProcessInfo.processInfo.systemUptime

    private static let watchedTypes: [UInt32] = [
        RawEventType.keyDown, RawEventType.flagsChanged, RawEventType.mouseMoved,
        RawEventType.leftMouseDown, RawEventType.rightMouseDown, RawEventType.otherMouseDown,
        RawEventType.leftMouseDragged, RawEventType.scrollWheel,
    ]

    func start() {
        createTapIfAllowed()
        timer = Timer.scheduledTimer(withTimeInterval: Config.idleCheckSeconds,
                                     repeats: true) { [weak self] _ in self?.tick() }
    }

    /// Restart the countdown (after an unlock, or a failed lock attempt).
    func markActive() {
        lastRealInput = ProcessInfo.processInfo.systemUptime
    }

    private func tick() {
        if tap == nil { createTapIfAllowed() }
        guard let limit = idleLimit() else { return }
        if secondsIdle() >= limit {
            markActive()
            onIdle()
        }
    }

    private func secondsIdle() -> TimeInterval {
        if tap != nil {
            return ProcessInfo.processInfo.systemUptime - lastRealInput
        }
        // Without Input Monitoring, fall back to the system idle time (agents' input counts).
        guard let anyInput = CGEventType(rawValue: UInt32.max) else { return 0 }
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: anyInput)
    }

    private func createTapIfAllowed() {
        guard tap == nil, Permissions.inputMonitoring else { return }
        let mask = Self.watchedTypes.reduce(CGEventMask(0)) {
            $0 | (CGEventMask(1) << CGEventMask($1))
        }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            if let refcon {
                let watcher = Unmanaged<IdleWatcher>.fromOpaque(refcon).takeUnretainedValue()
                watcher.seen(type: type, event: event)
            }
            return Unmanaged.passUnretained(event)
        }
        guard let newTap = CGEvent.tapCreate(tap: .cghidEventTap, place: .tailAppendEventTap,
                                             options: .listenOnly, eventsOfInterest: mask,
                                             callback: callback,
                                             userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            log.error("idle.tap.failed")
            return
        }
        let newSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), newSource, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        tap = newTap
        source = newSource
    }

    private func seen(type: CGEventType, event: CGEvent) {
        let raw = type.rawValue
        if raw == RawEventType.tapDisabledByTimeout || raw == RawEventType.tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            return
        }
        if InputRules.isHardware(sourcePID: event.getIntegerValueField(.eventSourceUnixProcessID)) {
            lastRealInput = ProcessInfo.processInfo.systemUptime
        }
    }
}
