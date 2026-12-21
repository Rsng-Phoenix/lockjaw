import Foundation

/// Watches key presses while locked and says when the last keys typed are the password.
/// Nothing is shown for right or wrong keys; the only signal is the unlock itself.
final class PasswordMatcher {
    private let record: PasswordRecord
    private var typed: [KeyToken] = []

    init(record: PasswordRecord) {
        self.record = record
    }

    /// Returns true when this key press completes the password.
    func handle(_ action: KeyAction) -> Bool {
        switch action {
        case .add(let token):
            typed.append(token)
            if typed.count > Config.typedKeyMemory {
                typed.removeFirst(typed.count - Config.typedKeyMemory)
            }
            guard typed.count >= record.length else { return false }
            return PasswordHasher.matches(typed.suffix(record.length), record: record)
        case .removeLast:
            if !typed.isEmpty { typed.removeLast() }
            return false
        case .submit, .cancel, .ignore:
            return false
        }
    }

    func clear() {
        typed.removeAll()
    }
}
