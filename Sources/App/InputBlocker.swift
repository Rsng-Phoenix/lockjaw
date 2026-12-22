import AppKit

protocol InputBlockerDelegate: AnyObject {
    /// A real key was pressed while locked (it has already been blocked).
    func blockedKeyDown(_ event: CGEvent, shiftHeld: Bool)
    /// A real click was blocked (button press, Quartz coordinates).
    func blockedClick(at location: CGPoint)
    /// The power / Touch ID button was pressed while locked.
    func powerKeyPressed()
    /// Screen areas (Quartz coordinates) where real clicks may go through.
    func allowedClickRects() -> [CGRect]
}

/// Catches real keyboard and trackpad input before any app sees it, and drops it.
/// Lives only while locked: start() on lock, stop() on unlock. If the app crashes or
/// is killed, macOS removes the catch and the keyboard works again.
final class InputBlocker {
    weak var delegate: InputBlockerDelegate?
    /// When a real key, click or scroll last came in while locked (uptime seconds).
    private(set) var lastHardwareInput: TimeInterval = 0

    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var shiftHeld = false
    /// The modifier keys held as of the last event (to tell a press from a release).
    private var modifierFlags: UInt64 = 0
    /// Which presses were blocked, so only their releases are blocked too.
    private var presses = PressTracker()
    private var isActive = false
    /// macOS's own lock screen is up: let everything through there, but stay locked.
    var isPaused = false
    /// Gesture types already logged during this lock (test aid: one line per type).
    private var gesturesSeen = Set<UInt32>()

    var isRunning: Bool { tap != nil }

    func start() -> Bool {
        guard tap == nil else { return true }
        let callback: CGEventTapCallBack = { _, type, event, refcon in
            guard let refcon else { return Unmanaged.passUnretained(event) }
            let blocker = Unmanaged<InputBlocker>.fromOpaque(refcon).takeUnretainedValue()
            return blocker.handle(type: type, event: event)
        }
        guard let newTap = CGEvent.tapCreate(tap: .cghidEventTap, place: .headInsertEventTap,
                                             options: .defaultTap,
                                             eventsOfInterest: InputRules.blockingMask,
                                             callback: callback,
                                             userInfo: Unmanaged.passUnretained(self).toOpaque())
        else {
            log.error("blocker.start.failed reason=no-accessibility-permission")
            return false
        }
        let newSource = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, newTap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), newSource, .commonModes)
        CGEvent.tapEnable(tap: newTap, enable: true)
        tap = newTap
        source = newSource
        // Keys held right now (e.g. Control in a Control-click on the menu bar icon) count
        // as held, so letting go of them later is seen as a release and gets through.
        let heldNow = CGEventSource.flagsState(.hidSystemState)
        modifierFlags = heldNow.rawValue
        shiftHeld = heldNow.contains(.maskShift)
        presses.reset()
        gesturesSeen.removeAll()
        isActive = true
        return true
    }

    /// After sleep, switch the catch back on if macOS turned it off meanwhile.
    func ensureEnabled() {
        guard let tap, !CGEvent.tapIsEnabled(tap: tap) else { return }
        CGEvent.tapEnable(tap: tap, enable: true)
        log.notice("blocker.reenabled reason=wake")
    }

    /// For quitting, never from inside the catch's callback: turns the catch off right away
    /// (the main thread may then be busy for seconds, and a catch that can't answer slows
    /// every key), then stops as usual.
    func stopNow() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false) }
        stop()
    }

    /// Lets everything through at once, then removes the catch on the next run-loop turn.
    /// (stop() is often called from inside the catch's own callback, the moment the last
    /// password key arrives, and removing it from inside that callback is not safe.)
    func stop() {
        isActive = false
        let oldTap = tap
        let oldSource = source
        tap = nil
        source = nil
        DispatchQueue.main.async {
            if let oldTap {
                CGEvent.tapEnable(tap: oldTap, enable: false)
                CFMachPortInvalidate(oldTap)
            }
            if let oldSource {
                CFRunLoopRemoveSource(CFRunLoopGetMain(), oldSource, .commonModes)
            }
        }
    }

    private func handle(type: CGEventType, event: CGEvent) -> Unmanaged<CGEvent>? {
        let raw = type.rawValue
        let pass = Unmanaged.passUnretained(event)

        if raw == RawEventType.tapDisabledByTimeout || raw == RawEventType.tapDisabledByUserInput {
            if let tap { CGEvent.tapEnable(tap: tap, enable: true) }
            log.notice("blocker.reenabled raw=\(raw, privacy: .public)")
            return pass
        }

        guard isActive, !isPaused else { return pass }
        let pid = event.getIntegerValueField(.eventSourceUnixProcessID)
        if InputRules.gestureTypes.contains(raw) {
            // (A real one still counts as use, for the blackout.)
            if InputRules.isHardware(sourcePID: pid) { lastHardwareInput = ProcessInfo.processInfo.systemUptime }
            if gesturesSeen.insert(raw).inserted {
                log.notice("gesture.blocked type=\(raw, privacy: .public) pid=\(pid, privacy: .public)")
            }
            return nil
        }
        guard InputRules.isHardware(sourcePID: pid) else { return pass }
        lastHardwareInput = ProcessInfo.processInfo.systemUptime

        switch raw {
        case RawEventType.keyDown:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            presses.keyPressBlocked(keyCode, isRepeat: isRepeat)
            delegate?.blockedKeyDown(event, shiftHeld: shiftHeld)
            return nil
        case RawEventType.keyUp:
            let keyCode = event.getIntegerValueField(.keyboardEventKeycode)
            return presses.shouldBlockKeyRelease(keyCode) ? nil : pass
        case RawEventType.flagsChanged:
            let newFlags = event.flags.rawValue
            let isRelease = InputRules.isModifierRelease(previousFlags: modifierFlags,
                                                         newFlags: newFlags)
            modifierFlags = newFlags
            shiftHeld = event.flags.contains(.maskShift)
            return isRelease ? pass : nil
        case RawEventType.systemDefined:
            guard let nsEvent = NSEvent(cgEvent: event) else { return nil }
            let subtype = Int(nsEvent.subtype.rawValue)
            let data1 = nsEvent.data1
            if InputRules.isPowerKeyPress(subtype: subtype, data1: data1) {
                log.notice("lock.powerkey subtype=\(subtype, privacy: .public)")
                delegate?.powerKeyPressed()
            }
            let decision = InputRules.decideSystemDefined(subtype: subtype, data1: data1)
            return decision == .pass ? pass : nil
        case _ where RawEventType.mouseButtonUps.contains(raw):
            // A release follows its press: blocked only if the press was blocked.
            let button = event.getIntegerValueField(.mouseEventButtonNumber)
            return presses.shouldBlockButtonRelease(button) ? nil : pass
        case _ where RawEventType.mouseButtonDowns.contains(raw):
            let rects = delegate?.allowedClickRects() ?? []
            if InputRules.decideMouseButton(at: event.location, allowedRects: rects) == .pass {
                return pass
            }
            presses.buttonPressBlocked(event.getIntegerValueField(.mouseEventButtonNumber))
            delegate?.blockedClick(at: event.location)
            return nil
        default:
            // Drags, scrolling and trackpad gestures: dropped, nothing shown.
            return nil
        }
    }
}
