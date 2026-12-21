import Foundation

/// One key press of the KeyLock password: the physical key plus Shift.
/// Caps Lock and the keyboard layout (English, Hindi…) are left out on purpose,
/// so the same fingers always type the same password.
struct KeyToken: Hashable, Codable {
    let keyCode: UInt16
    let shift: Bool

    var raw: UInt32 { UInt32(keyCode) | (shift ? 0x1_0000 : 0) }
}

/// What a key press means while typing a password.
enum KeyAction: Equatable {
    case add(KeyToken)
    case removeLast
    case submit
    case cancel
    case ignore
}

/// macOS virtual key codes used here (Carbon kVK_* values).
enum KeyCodes {
    static let returnKey: UInt16 = 36
    static let tab: UInt16 = 48
    static let delete: UInt16 = 51
    static let escape: UInt16 = 53
    static let keypadEnter: UInt16 = 76
    static let keypadClear: UInt16 = 71
    static let space: UInt16 = 49
    static let downArrow: UInt16 = 125
    static let upArrow: UInt16 = 126

    /// Letters, digits, punctuation and space sit at 0–50; the number pad at 65–92.
    /// Function keys, arrows and media keys are never part of a password.
    static func isTypingKey(_ code: UInt16) -> Bool {
        if code <= 50 { return code != returnKey && code != tab && code != delete }
        if (65...92).contains(code) { return code != keypadEnter && code != keypadClear }
        return false
    }
}

enum KeyEntry {
    static func action(keyCode: UInt16, shift: Bool, command: Bool, control: Bool,
                       isRepeat: Bool) -> KeyAction {
        if isRepeat { return .ignore }
        switch keyCode {
        case KeyCodes.delete: return .removeLast
        case KeyCodes.returnKey, KeyCodes.keypadEnter: return .submit
        case KeyCodes.escape: return .cancel
        default: break
        }
        if command || control || !KeyCodes.isTypingKey(keyCode) { return .ignore }
        return .add(KeyToken(keyCode: keyCode, shift: shift))
    }
}
