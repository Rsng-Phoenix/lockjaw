import CoreGraphics
import Foundation

/// Ranks app names for the fake search: names starting with what was typed first,
/// then a word starting with it, then names containing it.
enum AppSearch {
    static func rank(_ names: [String], query: String, limit: Int) -> [String] {
        let typed = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !typed.isEmpty, limit > 0 else { return [] }
        let scored: [(name: String, score: Int)] = names.compactMap { name in
            let lower = name.lowercased()
            if lower.hasPrefix(typed) { return (name, 0) }
            if lower.split(separator: " ").contains(where: { $0.hasPrefix(typed) }) {
                return (name, 1)
            }
            if lower.contains(typed) { return (name, 2) }
            return nil
        }
        let sorted = scored.sorted { left, right in
            if left.score != right.score { return left.score < right.score }
            if left.name.count != right.name.count { return left.name.count < right.name.count }
            return left.name < right.name
        }
        return Array(sorted.prefix(limit).map(\.name))
    }
}

extension AppSearch {
    /// The decoy names still missing from the installed apps (case ignored, and a decoy
    /// counts as present when an installed name contains it).
    static func missingDecoys(installed: [String], decoys: [String]) -> [String] {
        decoys.filter { decoy in
            !installed.contains { $0.localizedCaseInsensitiveContains(decoy) }
        }
    }
}

/// The invisible spot in the bottom-right corner of each screen that opens the
/// Touch ID / Mac password panel. Quartz coordinates (y grows downward).
enum CornerSpot {
    static func rect(screen: CGRect, size: CGFloat) -> CGRect {
        CGRect(x: screen.maxX - size, y: screen.maxY - size, width: size, height: size)
    }
}

enum SurpriseText {
    /// What the reveal shows: the owner's text, or the default when it is empty.
    static func display(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? Config.defaultSurpriseText : String(trimmed.prefix(Config.surpriseTextMaxLength))
    }
}
