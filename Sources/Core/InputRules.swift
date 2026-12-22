import CoreGraphics
import Foundation

/// Raw Quartz event type numbers. Some (system-defined, gestures) have no Swift case,
/// so everything is compared by number.
enum RawEventType {
    static let leftMouseDown: UInt32 = 1
    static let leftMouseUp: UInt32 = 2
    static let rightMouseDown: UInt32 = 3
    static let rightMouseUp: UInt32 = 4
    static let mouseMoved: UInt32 = 5
    static let leftMouseDragged: UInt32 = 6
    static let rightMouseDragged: UInt32 = 7
    static let keyDown: UInt32 = 10
    static let keyUp: UInt32 = 11
    static let flagsChanged: UInt32 = 12
    static let systemDefined: UInt32 = 14
    static let rotate: UInt32 = 18
    static let beginGesture: UInt32 = 19
    static let endGesture: UInt32 = 20
    static let scrollWheel: UInt32 = 22
    static let otherMouseDown: UInt32 = 25
    static let otherMouseUp: UInt32 = 26
    static let otherMouseDragged: UInt32 = 27
    static let gesture: UInt32 = 29
    static let magnify: UInt32 = 30
    static let swipe: UInt32 = 31
    static let smartMagnify: UInt32 = 32
    static let pressure: UInt32 = 34
    static let tapDisabledByTimeout: UInt32 = 0xFFFF_FFFE
    static let tapDisabledByUserInput: UInt32 = 0xFFFF_FFFF

    static let mouseButtonDowns: Set<UInt32> = [leftMouseDown, rightMouseDown, otherMouseDown]
    static let mouseButtonUps: Set<UInt32> = [leftMouseUp, rightMouseUp, otherMouseUp]
}

enum InputDecision: Equatable {
    case pass
    case block
}

/// The rules for what gets through while locked. Pure functions, so they are tested
/// in tools/Checks without touching a real keyboard.
enum InputRules {
    /// Everything the lock catches. Mouse movement is not in the list, so it always works.
    static let blockedTypes: [UInt32] = [
        RawEventType.keyDown, RawEventType.keyUp, RawEventType.flagsChanged,
        RawEventType.systemDefined,
        RawEventType.leftMouseDown, RawEventType.leftMouseUp,
        RawEventType.rightMouseDown, RawEventType.rightMouseUp,
        RawEventType.otherMouseDown, RawEventType.otherMouseUp,
        RawEventType.leftMouseDragged, RawEventType.rightMouseDragged,
        RawEventType.otherMouseDragged, RawEventType.scrollWheel,
        RawEventType.rotate, RawEventType.beginGesture, RawEventType.endGesture,
        RawEventType.gesture, RawEventType.magnify, RawEventType.swipe,
        RawEventType.smartMagnify, RawEventType.pressure,
    ]

    static var blockingMask: CGEventMask {
        blockedTypes.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1)) }
    }

    /// Trackpad gestures (swipes, pinch, rotate). Blocked while locked whatever their source:
    /// remote desktop and agents never send them, and the system may build them in a
    /// helper process, which would otherwise make them look like software input.
    static let gestureTypes: Set<UInt32> = [
        RawEventType.rotate, RawEventType.beginGesture, RawEventType.endGesture,
        RawEventType.gesture, RawEventType.magnify, RawEventType.swipe,
        RawEventType.smartMagnify, RawEventType.pressure,
    ]

    /// Special-key codes (NX_KEYTYPE_*) that stay allowed: volume, mute, brightness and
    /// play / next / previous. Keyboard backlight, Caps Lock, power, eject stay blocked.
    static let allowedSpecialKeys: Set<Int> = [
        0,  // sound up (F12)
        1,  // sound down (F11)
        2,  // brightness up (F2)
        3,  // brightness down (F1)
        7,  // mute (F10)
        16, // play / pause (F8)
        17, // next (F9)
        18, // previous (F7)
        19, // fast forward
        20, // rewind
    ]
    /// NX_SUBTYPE_AUX_CONTROL_BUTTONS: the subtype carrying the special keys above.
    static let specialKeySubtype = 8
    /// The power / Touch ID button: NX_SUBTYPE_POWER_KEY on its own, or NX_KEYTYPE_POWER
    /// among the special keys. Still blocked; pressing it starts Touch ID while locked.
    static let powerKeySubtype = 1
    static let powerKeyType = 6
    /// Macs with a Touch ID button report a press of it with this subtype (seen on a
    /// MacBook running macOS 27; key type 0).
    static let touchIDButtonSubtype = 16
    /// Special-key state in data1: 0x0A pressed, 0x0B released.
    static let specialKeyDownState = 0x0A

    /// Real keyboards and trackpads have no sending process (pid 0). Remote desktop
    /// tools and agents post events from a process, and those always pass.
    static func isHardware(sourcePID: Int64) -> Bool {
        sourcePID == 0
    }

    static func decideMouseButton(at location: CGPoint, allowedRects: [CGRect]) -> InputDecision {
        allowedRects.contains { $0.contains(location) } ? .pass : .block
    }

    static func specialKeyType(data1: Int) -> Int {
        (data1 >> 16) & 0xFFFF
    }

    static func specialKeyIsDown(data1: Int) -> Bool {
        (data1 & 0xFF00) >> 8 == specialKeyDownState
    }

    /// The power / Touch ID button was pressed (not released).
    static func isPowerKeyPress(subtype: Int, data1: Int) -> Bool {
        if subtype == powerKeySubtype || subtype == touchIDButtonSubtype { return true }
        return subtype == specialKeySubtype && specialKeyType(data1: data1) == powerKeyType
            && specialKeyIsDown(data1: data1)
    }

    static func decideSystemDefined(subtype: Int, data1: Int) -> InputDecision {
        guard subtype == specialKeySubtype else { return .block }
        return allowedSpecialKeys.contains(specialKeyType(data1: data1)) ? .pass : .block
    }

    /// Modifier bits in an event's flags: Caps Lock, Shift, Control, Option, Command, Fn.
    static let modifierMask: UInt64 = 0x0001_0000 | 0x0002_0000 | 0x0004_0000 | 0x0008_0000
        | 0x0010_0000 | 0x0080_0000

    /// A modifier key was let go: the held modifiers are now fewer, none added. Always let
    /// through, so a key held when the lock started is not left "stuck" (a stuck Control
    /// turns every click into a right-click). Letting go of a key can't type anything.
    static func isModifierRelease(previousFlags: UInt64, newFlags: UInt64) -> Bool {
        let before = previousFlags & modifierMask
        let after = newFlags & modifierMask
        return after != before && after & ~before == 0
    }
}

/// Keeps every press and its release together while locked: a release is blocked only
/// when its own press was blocked. A press made before the lock started (or let through,
/// on an allowed spot) keeps its release, so macOS never thinks a button or key is still
/// held down. (A right button left "down" makes the next clicks act as right-clicks.)
struct PressTracker {
    private var blockedButtons = Set<Int64>()
    private var blockedKeys = Set<Int64>()

    mutating func reset() {
        blockedButtons.removeAll()
        blockedKeys.removeAll()
    }

    mutating func buttonPressBlocked(_ button: Int64) {
        blockedButtons.insert(button)
    }

    /// Whether to block this button's release (only when its press was blocked).
    mutating func shouldBlockButtonRelease(_ button: Int64) -> Bool {
        blockedButtons.remove(button) != nil
    }

    /// Key repeats are not recorded: a key held down since before the lock repeats, and
    /// its release must still get through.
    mutating func keyPressBlocked(_ keyCode: Int64, isRepeat: Bool) {
        guard !isRepeat else { return }
        blockedKeys.insert(keyCode)
    }

    mutating func shouldBlockKeyRelease(_ keyCode: Int64) -> Bool {
        blockedKeys.remove(keyCode) != nil
    }
}
