import Foundation

/// The full-screen lock and unlock animation (Settings → Look).
enum LockAnimationStyle: String, CaseIterable {
    case glassRings, iris, curtain, pulse, fade, none

    var title: String {
        switch self {
        case .glassRings: return "Glass rings"
        case .iris: return "Iris"
        case .curtain: return "Curtain"
        case .pulse: return "Pulse"
        case .fade: return "Fade"
        case .none: return "None"
        }
    }

    /// A stored name, or the default when it's missing or unknown.
    static func stored(_ raw: String?) -> LockAnimationStyle {
        raw.flatMap(LockAnimationStyle.init(rawValue:)) ?? Config.defaultLockAnimation
    }
}

/// The menu bar icon's lock and unlock motion (Settings → Look).
enum IconAnimationStyle: String, CaseIterable {
    case lockDrop, fade, none

    var title: String {
        switch self {
        case .lockDrop: return "Lock drop"
        case .fade: return "Fade"
        case .none: return "None"
        }
    }

    static func stored(_ raw: String?) -> IconAnimationStyle {
        raw.flatMap(IconAnimationStyle.init(rawValue:)) ?? Config.defaultIconAnimation
    }
}

/// The words on the privacy cover: the owner's own, one line. Empty means no words at all.
enum CoverText {
    /// While typing: one line (a line break, CR LF too, becomes one space), at most
    /// Config.coverTextMaxLength characters; spaces stay, so typing a space isn't undone.
    static func typing(_ typed: String) -> String {
        let oneLine = typed.replacingOccurrences(of: "\r\n", with: " ")
            .components(separatedBy: .newlines).joined(separator: " ")
        return String(oneLine.prefix(Config.coverTextMaxLength))
    }

    /// What is kept: as typed, without spaces at the ends (cleaning it again changes nothing).
    static func cleaned(_ typed: String) -> String {
        typing(typed.trimmingCharacters(in: .whitespacesAndNewlines)).trimmingCharacters(in: .whitespaces)
    }

    /// What the cover shows (nil = no words): the stored text, or the default if none is stored.
    static func shown(_ stored: String?) -> String? {
        let text = cleaned(stored ?? Config.coverText)
        return text.isEmpty ? nil : text
    }
}
