import Foundation

/// When each part of the lock animation starts and ends, worked out from Config so a
/// change to one number (more rings, a longer flight) can never cut a later part short.
/// Times are seconds from the start of the animation.
struct LockTimeline {
    let ringStarts: [TimeInterval]
    let ringTravel: TimeInterval
    /// The last ring reaches the centre.
    let ringsEnd: TimeInterval
    let pulseStart: TimeInterval
    let pulseEnd: TimeInterval
    /// nil when the corner lock is off (no flight).
    let flightStart: TimeInterval?
    /// When the corner lock should appear (flight end), or the pulse end without a flight.
    let landed: TimeInterval
    /// Every layer has finished.
    let end: TimeInterval

    init(flies: Bool) {
        ringStarts = (0..<Config.lockRings).map { Double($0) * Config.lockRingGap }
        ringTravel = Config.lockRingTravel
        ringsEnd = (ringStarts.last ?? 0) + ringTravel
        pulseStart = max(ringsEnd - Config.lockPulseOverlap, 0)
        pulseEnd = pulseStart + Config.lockPulseSeconds
        flightStart = flies ? ringsEnd : nil
        landed = flightStart.map { $0 + Config.lockFlightSeconds } ?? pulseEnd
        end = max(ringsEnd, pulseEnd, landed)
    }
}

/// When each part of the unlock animation starts and ends: the flight from the corner
/// lock (if any), then the drop and the ripple.
struct UnlockTimeline {
    /// The drop lands and the ripple starts (0 without a flight).
    let rippleStart: TimeInterval
    let ringStarts: [TimeInterval]
    let end: TimeInterval

    init(flies: Bool) {
        let start = flies ? Config.unlockFlightSeconds : 0
        rippleStart = start
        ringStarts = (0..<Config.unlockRippleRings).map { start + Double($0) * Config.unlockRippleGap }
        end = start + Config.unlockAnimationSeconds
    }

    /// Each ring runs until the ripple ends, so later rings travel for less time.
    func duration(ofRingAt index: Int) -> TimeInterval {
        end - ringStarts[index]
    }
}
