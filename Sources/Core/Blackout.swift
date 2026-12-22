import Foundation

/// The black cover's blackout: while locked with the black cover, the built-in screen is
/// turned fully off (brightness 0, so not even the pointer shows) once nobody has touched the
/// real keyboard or trackpad for a while; any real input lights it again (the cover still on).
enum BlackoutRules {
    /// `delaySeconds` 0 = never. `secondsSinceInput` counts from the lock too, so the cover is
    /// always seen for the delay first (also after an auto-lock).
    static func shouldBeDark(locked: Bool, blackCoverShown: Bool, delaySeconds: Int,
                             secondsSinceInput: TimeInterval) -> Bool {
        locked && blackCoverShown && delaySeconds > 0 && secondsSinceInput >= TimeInterval(delaySeconds)
    }

    /// A stored delay, or the default when it isn't one of the choices.
    static func delay(stored: Int?) -> Int {
        guard let stored, Config.blackoutDelayChoices.contains(stored) else { return Config.defaultBlackoutDelaySeconds }
        return stored
    }
}

/// What the screen dimmer does when one of its two reasons (lid-closed mode, the blackout)
/// changes. One saved brightness serves both, so it is saved only when nobody had the screen
/// dark yet (never the other's 0) and put back only when nobody wants it dark any more.
enum DimStep: Equatable { case nothing, saveAndDim, restore }

enum DimRules {
    /// `alreadyDark`: a brightness is saved (or the lid's black window is up). `stopping`:
    /// Lockjaw is quitting, so nothing dims any more (putting back still works).
    static func step(wantsDark: Bool, otherWantsDark: Bool, alreadyDark: Bool, stopping: Bool = false) -> DimStep {
        if wantsDark { return alreadyDark || stopping ? .nothing : .saveAndDim }
        return !otherWantsDark && alreadyDark ? .restore : .nothing
    }
}
