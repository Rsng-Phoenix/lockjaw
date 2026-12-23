import Foundation
import IOKit.ps
import IOKit.pwr_mgt

/// Asks macOS to keep the Mac (and, if wanted, the display) awake: the same request
/// `caffeinate` makes. One request at a time, named so `pmset -g assertions` shows it.
/// macOS drops it by itself if Lockjaw quits or crashes, so the Mac never stays awake for good.
final class PowerKeeper {
    private var assertion: IOPMAssertionID = 0
    private(set) var level: AwakeLevel = .none
    /// The level macOS last refused, so a refusal is logged once, not every second.
    private var refusedLevel: AwakeLevel?

    func apply(_ newLevel: AwakeLevel) {
        guard newLevel != level else {
            refusedLevel = nil   // back where it is: a later refusal gets logged again
            return
        }
        guard newLevel != .none else {
            release()
            level = .none
            refusedLevel = nil
            log.notice("awake.level none")
            return
        }
        let type = newLevel == .display
            ? kIOPMAssertionTypePreventUserIdleDisplaySleep
            : kIOPMAssertionTypePreventUserIdleSystemSleep
        var id: IOPMAssertionID = 0
        // The new request is made before the old one goes, so there's no moment with neither.
        let result = IOPMAssertionCreateWithName(type as CFString,
                                                 IOPMAssertionLevel(kIOPMAssertionLevelOn),
                                                 Config.keepAwakeReason as CFString, &id)
        guard result == kIOReturnSuccess else {
            if refusedLevel != newLevel { log.error("awake.failed code=\(result, privacy: .public)") }
            refusedLevel = newLevel
            return
        }
        release()
        assertion = id
        level = newLevel
        refusedLevel = nil
        log.notice("awake.level \(newLevel.logName, privacy: .public)")
    }

    private func release() {
        guard assertion != 0 else { return }
        let status = IOPMAssertionRelease(assertion)
        if status != kIOReturnSuccess { log.error("awake.release-failed code=\(status, privacy: .public)") }
        assertion = 0
    }

    /// The internal battery: whether the Mac runs on it, and its charge in percent.
    /// nil on a Mac without a battery.
    static func battery() -> (onBattery: Bool, percent: Int)? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef]
        else { return nil }
        for source in sources {
            guard let description = IOPSGetPowerSourceDescription(info, source)?
                    .takeUnretainedValue() as? [String: Any],
                  description[kIOPSTypeKey] as? String == kIOPSInternalBatteryType,
                  let current = description[kIOPSCurrentCapacityKey] as? Int,
                  let maximum = description[kIOPSMaxCapacityKey] as? Int, maximum > 0
            else { continue }
            let onBattery = description[kIOPSPowerSourceStateKey] as? String == kIOPSBatteryPowerValue
            return (onBattery, current * 100 / maximum)
        }
        return nil
    }
}
