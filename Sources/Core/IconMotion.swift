import Foundation

/// Where the lock in the menu bar icon is and how it looks (icon grid units, y down).
struct LockPose: Equatable {
    var offsetY: Double = 0      // above its resting place when negative
    var scaleX: Double = 1
    var scaleY: Double = 1
    var alpha: Double = 1
    var shackleOpen: Double = 0  // 0 shut … 1 open
}

/// The menu bar icon's look: the laptop, its screen lit while the Mac is kept awake, the
/// keyboard dark while locked, the lock on the screen, or a mark (paused, warning).
struct IconLook: Equatable {
    enum Mark: Equatable { case none, pause, warning }
    var screenLit = false
    var keyboardDark: Double = 0  // 0 open … 1 locked
    var lock: LockPose? = nil
    var mark: Mark = .none

    /// The icon for a state: screen lit while the Mac is kept awake; locked = lock on the
    /// screen and the keyboard dark ("!" instead when secure typing hides keys); pause bars
    /// while auto-lock (when on) is paused.
    static func current(locked: Bool, secureTyping: Bool, paused: Bool, autoLock: Bool,
                        keepingAwake: Bool) -> IconLook {
        var look = IconLook(screenLit: keepingAwake)
        if locked {
            look.keyboardDark = 1
            if secureTyping { look.mark = .warning } else { look.lock = LockPose() }
        } else if paused && autoLock {
            look.mark = .pause
        }
        return look
    }

    /// What VoiceOver reads for the icon.
    var spokenState: String {
        let locked = lock != nil || mark == .warning
        var parts = [locked ? "locked" : "unlocked"]
        if mark == .warning { parts.append("secure typing is on, so keys may get through") }
        if mark == .pause { parts.append("auto-lock paused") }
        if screenLit { parts.append("keeping this Mac awake") }
        return parts.joined(separator: ", ")
    }
}

/// The lock dropping in (falls, squashes, clicks shut, keyboard goes dark) and lifting away
/// on unlock. `t` runs 0…1 over the animation. The fractions below are the curve's shape:
/// fall until 0.5, squash until 0.62, shackle shut by 0.74, keyboard dark by 0.92.
enum IconMotion {
    static var dropHeight: Double { Config.menuIconDropHeight }
    static var squash: Double { Config.menuIconSquash }

    static func locking(_ base: IconLook, t raw: Double) -> IconLook {
        let t = min(max(raw, 0), 1)
        var look = base
        var pose = LockPose()
        if t < 0.5 {
            let fall = t / 0.5
            pose.offsetY = -dropHeight * (1 - fall * fall)       // speeds up as it falls
            pose.alpha = min(1, t / 0.15)                         // appears as it starts
            pose.shackleOpen = 1
        } else if t < 0.62 {
            let squash = sin((t - 0.5) / 0.12 * Double.pi)       // in and back out
            pose.scaleX = 1 + Self.squash * squash
            pose.scaleY = 1 - Self.squash * squash
            pose.shackleOpen = 1
        } else {
            pose.shackleOpen = max(0, 1 - (t - 0.62) / 0.12)     // clicks shut
        }
        look.lock = pose
        look.keyboardDark = t < 0.62 ? 0 : min(1, (t - 0.62) / 0.3)
        return look
    }

    /// The Fade style: the lock fades in where it rests and the keyboard darkens with it
    /// (unlocking is the same, backwards).
    static func fading(_ base: IconLook, t raw: Double, locking: Bool) -> IconLook {
        let t = min(max(raw, 0), 1)
        let shown = locking ? t : 1 - t
        var look = base
        var pose = LockPose()
        pose.alpha = shown
        look.lock = shown <= 0 ? nil : pose
        look.keyboardDark = shown
        return look
    }

    static func unlocking(_ base: IconLook, t raw: Double) -> IconLook {
        let t = min(max(raw, 0), 1)
        var look = base
        var pose = LockPose()
        pose.shackleOpen = min(1, t / 0.3)                       // opens first
        if t > 0.3 {
            let lift = (t - 0.3) / 0.7
            pose.offsetY = -dropHeight * lift * lift
            pose.alpha = 1 - lift
        }
        look.lock = t >= 1 ? nil : pose
        look.keyboardDark = max(0, 1 - t / 0.8)
        return look
    }
}

/// Plays the motions over time: a reverse while one plays runs the same motion backwards
/// from where it is (so the icon never jumps), and a second reverse runs it forwards again.
struct IconAnimator: Equatable {
    private(set) var locking = true
    private(set) var progress = 0.0
    private(set) var direction = 1.0
    private(set) var running = false
    private(set) var style = IconAnimationStyle.lockDrop

    /// Starts the motion towards locked or unlocked, or turns the running one around (in the
    /// style it started with, so it never jumps).
    mutating func start(locking toLocking: Bool, style newStyle: IconAnimationStyle = .lockDrop) {
        if running {
            direction = locking == toLocking ? 1 : -1
            return
        }
        style = newStyle
        locking = toLocking
        progress = 0
        direction = 1
        running = true
    }

    /// Moves on by `seconds` and gives the frame to show; `running` is false after the last.
    /// The base gives the parts that don't move (the lit screen); the motion gives the rest.
    mutating func step(_ seconds: TimeInterval, base: IconLook) -> IconLook {
        let duration = locking ? Config.menuIconLockSeconds : Config.menuIconUnlockSeconds
        progress = min(1, max(0, progress + direction * seconds / duration))
        // (The motion sets the lock and the keyboard; a mark would hide the lock.)
        var still = base
        still.mark = .none
        let frame = style == .fade ? IconMotion.fading(still, t: progress, locking: locking)
            : locking ? IconMotion.locking(still, t: progress) : IconMotion.unlocking(still, t: progress)
        if direction > 0 ? progress >= 1 : progress <= 0 { running = false }
        return frame
    }
}
