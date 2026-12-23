import AppKit
import IOKit

/// Lid-closed mode: keeps the Mac awake with the lid shut (macOS would otherwise sleep it at
/// once), dims the built-in screen while the lid is closed, and cools the Mac with Low Power
/// Mode when it gets hot. Switching lid-close sleep and Low Power Mode needs root: Lockjaw
/// asks for the admin password once and installs one sudoers rule that allows exactly the
/// PmsetCommand list; turning the mode off removes it.
///
/// Lockjaw only ever undoes its own changes: if lid-close sleep was already off (another app,
/// such as Amphetamine, or the owner), it is left alone, and never turned back on.
final class LidKeeper {
    /// Lockjaw switched lid-close sleep off (saved, so a crash is undone at next start). Stays
    /// set while turning it back on fails, so it is retried and shown.
    private(set) var sleepDisabled = UserDefaults.standard.bool(forKey: SettingsKeys.sleepDisabledByLockjaw) {
        didSet { UserDefaults.standard.set(sleepDisabled, forKey: SettingsKeys.sleepDisabledByLockjaw) }
    }
    /// The power source Lockjaw turned Low Power Mode on for, if it did.
    private var lowPowerSource = UserDefaults.standard.string(forKey: SettingsKeys.lowPowerSourceByLockjaw)
        .flatMap(PowerSource.init(rawValue:)) {
        didSet { UserDefaults.standard.set(lowPowerSource?.rawValue, forKey: SettingsKeys.lowPowerSourceByLockjaw) }
    }
    /// Turning lid-close sleep / Low Power Mode back failed (the rule was removed by hand?):
    /// shown in Settings with the command to fix it.
    private(set) var restoreFailed = false
    private(set) var lowPowerRestoreFailed = false
    var lowPowerFixCommand: String? {
        lowPowerSource.map { PmsetCommand.lowPower($0, false).sudoersLine }
    }
    private let dimmer = ScreenDimmer.shared
    private var wasLidClosed = false
    private var heat = HeatTracker()
    /// After a command fails, when it may be tried again (each command on its own).
    private var retryAfter: [String: Date] = [:]
    /// pmset waits on the run loop, where the 1-second timer can fire: no second run then.
    private var busy = false
    /// Quitting has started: nothing is switched on again.
    private var stopped = false
    /// The pmset command running right now (a quit waits for it before putting things back).
    private var inFlight: (process: Process, command: PmsetCommand)?
    /// Commands that timed out and were stopped but hadn't ended: while one still runs, its
    /// change may land at any moment, so what macOS shows doesn't say what's Lockjaw's.
    private var stragglers: [(process: Process, command: PmsetCommand)] = []
    /// Until then the Mac is logging out, restarting or shutting down, and is never told to
    /// sleep (a logout can be cancelled, so it doesn't last for ever).
    private var systemGoingDownUntil: Date?
    private var systemGoingDown: Bool { Date() < (systemGoingDownUntil ?? .distantPast) }
    /// "Sleep now" failed with the lid shut: it's tried again (a few times).
    private var sleepRetry = SleepNowRetry()
    /// How many "sleep now" commands were sent (restoreAll sends at most one).
    private var sleepNowAttempts = 0
    /// Sleep was just turned back on (or is being) and a "sleep now" for a shut lid hasn't been
    /// decided yet.
    private var sleepNowOwed = false
    /// The lid was just opened (the blackout counts that as use).
    var onLidOpened: (() -> Void)?
    /// What closing the lid does right now (as of the last refresh), for the menu.
    private(set) var closedLidStatus = ClosedLidStatus.notInUse
    /// The power source in use now (read live: a restore can run before the first refresh).
    private static var sourceInUse: PowerSource {
        PowerKeeper.battery()?.onBattery == true ? .battery : .charger
    }

    // MARK: Reading the Mac

    static var ruleFile: String? { LidRules.sudoersFile(uid: getuid()) }
    static var isRuleInstalled: Bool { ruleFile.map(FileManager.default.fileExists(atPath:)) ?? false }
    /// The early test build's shared rule file is still there (removed with Remove System Rule).
    static var legacyRuleExists: Bool { FileManager.default.fileExists(atPath: Config.legacySudoersFile) }

    /// Whether this Mac has a lid at all (desktops don't report one).
    static var hasLid: Bool { rootDomainFlag("AppleClamshellState") != nil }
    /// Whether the lid is closed (false on desktops).
    static var isLidClosed: Bool { rootDomainFlag("AppleClamshellState") ?? false }
    /// Docked: an external display is on and the Mac is on power, so macOS itself keeps a shut
    /// Mac awake (and someone may be using it). Not read from macOS's AppleClamshellCausesSleep:
    /// on a real MacBook that read No with the lid open on battery, so it doesn't mean "docked".
    static func isDocked(onCharger: Bool) -> Bool {
        LidRules.isDocked(onCharger: onCharger, externalDisplay: hasExternalDisplay)
    }

    static var hasExternalDisplay: Bool {
        var count: UInt32 = 0
        var ids = [CGDirectDisplayID](repeating: 0, count: Config.maxDisplays)
        guard CGGetOnlineDisplayList(UInt32(Config.maxDisplays), &ids, &count) == .success else { return false }
        return ids.prefix(Int(count)).contains { CGDisplayIsBuiltin($0) == 0 }
    }

    /// Whether macOS itself would sleep a shut Mac right now (on battery, or not docked).
    private static var lidCausesSleep: Bool {
        let battery = PowerKeeper.battery()
        return !isDocked(onCharger: !(battery?.onBattery ?? false))
    }
    /// Whether system sleep is switched off right now (by anyone: `pmset -g` SleepDisabled).
    static var sleepIsOff: Bool { rootDomainFlag("SleepDisabled") ?? false }

    static var heatLevel: HeatLevel {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return .normal
        case .fair: return .fair
        case .serious: return .serious
        case .critical: return .critical
        @unknown default: return .critical
        }
    }

    private static func rootDomainFlag(_ key: String) -> Bool? {
        let root = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("IOPMrootDomain"))
        guard root != 0 else { return nil }
        defer { IOObjectRelease(root) }
        return IORegistryEntryCreateCFProperty(root, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue() as? Bool
    }

    // MARK: Each refresh

    /// Applies lid-closed mode for this moment. `keepingAwake`: Lockjaw is keeping the Mac
    /// awake right now (Keep Awake or the while-locked switch). On battery it always stops
    /// below the low-battery level, whatever the Keep Awake battery switch says.
    func update(keepingAwake: Bool, switches: LidSwitches, dimWhenClosed: Bool,
                battery: (onBattery: Bool, percent: Int)?, lowBatteryPercent: Int) {
        guard !busy, !stopped else { return }
        busy = true
        defer { busy = false }
        let now = Date()
        let level = Self.heatLevel
        let lidClosed = Self.isLidClosed
        heat.note(level, shut: lidClosed && sleepDisabled && Self.lidCausesSleep, now: now,
                  coolDownSeconds: Config.heatCoolDownSeconds)
        // A MacBook whose power source can't be read counts as on battery and low (the safer side).
        let onBattery = battery?.onBattery ?? Self.hasLid
        let batteryLow = battery.map {
            KeepAwakeRules.batteryTooLow(onBattery: $0.onBattery, percent: $0.percent, threshold: lowBatteryPercent)
        } ?? Self.hasLid
        let tooHot = LidRules.tooHot(heat: level, tracker: heat, now: now, switches: switches,
                                     slowDownSeconds: Config.heatSlowDownSeconds, onBattery: onBattery)
        let ruleInstalled = Self.isRuleInstalled
        let wanted = ruleInstalled && LidRules.keepAwakeWithLidClosed(
            keepingAwake: keepingAwake, onCharger: !onBattery, batteryLow: batteryLow,
            tooHot: tooHot, switches: switches)

        let unsettled = stillRunning(Self.isSleepSwitch)
        switch LidRules.sleepAction(wanted: wanted, ours: sleepDisabled, sleepIsOff: Self.sleepIsOff,
                                    commandRunning: unsettled) {
        case .turnOff:
            // Still waiting to try again after a failure: nothing to do (or save) yet.
            guard mayRun(.disableSleep(true)) else { break }
            // Saved before the change, so a quit or crash in the middle still undoes it
            // (putting back checks the real state first).
            sleepDisabled = true
            if run(.disableSleep(true)) {
                log.notice("lid.sleep off")
            } else {
                // It may have worked before it failed or timed out: go by the real state (sleep
                // was on just before, so if it's off now, it's Lockjaw's change). A command that
                // hadn't ended may still switch it off, so it stays Lockjaw's to put back.
                sleepDisabled = stillRunning { $0 == .disableSleep(true) } || Self.sleepIsOff
            }
        case .turnBackOn:
            turnSleepBackOn(reason: tooHot ? "heat" : batteryLow ? "low-battery" : "settings")
        case .forget:
            // Sleep is back on without Lockjaw seeing it work: someone else (another app, the fix
            // command by hand), or Lockjaw's own command that timed out but worked. If Lockjaw
            // was turning it back on, a shut Mac still has to be told to sleep.
            let wasTurningBack = restoreFailed
            sleepDisabled = false
            restoreFailed = false
            log.notice("lid.sleep on-by-other")
            if wasTurningBack, !wanted { sleepIfStillShut() }
        case .none:
            if wanted { restoreFailed = false }   // lid mode runs on purpose again
        }
        if sleepRetry.pending {
            if !Self.isLidClosed || !Self.lidCausesSleep || Self.sleepIsOff || wanted {
                sleepRetry.reset()   // opened, docked, or kept awake again: no sleep owed
            } else if sleepRetry.due(now: Date()) {
                sleepIfStillShut(retrying: true)
            }
        }

        // (After the switch above, so it says what macOS really has now.)
        closedLidStatus = LidRules.closedLidStatus(
            hasLid: Self.hasLid, keepingAwake: keepingAwake, ruleInstalled: ruleInstalled, onCharger: !onBattery,
            batteryLow: batteryLow, tooHot: tooHot, switches: switches, sleepIsOff: Self.sleepIsOff,
            docked: !Self.lidCausesSleep)
        let shutByLockjaw = Self.isLidClosed && sleepDisabled && Self.lidCausesSleep   // (read fresh: pmset may have taken seconds)
        let lowPower = LidRules.wantsLowPower(keepingAwakeShut: shutByLockjaw, onBattery: onBattery,
                                              tracker: heat, switches: switches)
        let source: PowerSource = onBattery ? .battery : .charger
        // (Low Power Mode also waits while a stopped command of its own may still land.)
        if !stillRunning(Self.isLowPower) {
            if lowPower, let current = lowPowerSource, current != source {
                restoreLowPower()   // one for the other source (an older version's charger one): put it back first
            }
            if lowPower, lowPowerSource == nil, !ProcessInfo.processInfo.isLowPowerModeEnabled,
               mayRun(.lowPower(source, true)) {
                lowPowerSource = source   // saved first, like sleep above
                if run(.lowPower(source, true)) {
                    log.notice("lid.lowpower on heat=\(level.logName, privacy: .public)")
                } else if !stillRunning(Self.isLowPower), !ProcessInfo.processInfo.isLowPowerModeEnabled {
                    lowPowerSource = nil   // it really didn't happen (it was off just before)
                }
            } else if !lowPower, lowPowerSource != nil {
                restoreLowPower()
            }
        }

        // Read again: the pmset steps above can take seconds, and the lid may have opened.
        let lidShutNow = Self.isLidClosed
        if lidShutNow != wasLidClosed {
            wasLidClosed = lidShutNow
            if !lidShutNow {
                dimmer.lidOpened()
                onLidOpened?()
            }
            log.notice("lid.\(lidShutNow ? "closed" : "opened", privacy: .public) awake=\(self.sleepDisabled, privacy: .public) docked=\(!Self.lidCausesSleep, privacy: .public) darkSwitch=\(dimWhenClosed, privacy: .public)")
        }
        // Dark while all of these hold (also when sleep goes off after the lid shut); never when
        // docked, where a fallback cover could move to the external display. Put back once the
        // lid is open (with the lid shut nothing shows, and the display may be off).
        if lidShutNow && sleepDisabled && dimWhenClosed && Self.lidCausesSleep {
            dimmer.dim()
        } else if !lidShutNow {
            dimmer.restore()
        } else if !Self.lidCausesSleep {
            dimmer.removeCover()   // docked meanwhile: the cover could be on the external display now
        }
    }

    /// Everything back to how macOS had it. `stopping`: Lockjaw is quitting, so nothing is
    /// switched on again afterwards (the timer may still fire while pmset runs).
    /// (Its worst case is counted in Config.lidRestoreSteps: keep the two in step.)
    func restoreAll(stopping: Bool = false) {
        if stopping {
            stopped = true
            // Nothing may dim again while the steps below wait on pmset (the blackout's timer
            // still fires then).
            dimmer.stop()
        }
        let wasBusy = busy
        busy = true
        defer { busy = wasBusy }
        let interrupted = inFlight
        waitForCommandsInFlight()
        // Started inside a "sleep now" that went through: that owed sleep is settled.
        if let interrupted, interrupted.command == .sleepNow, !interrupted.process.isRunning,
           interrupted.process.terminationStatus == 0 {
            sleepNowOwed = false
            sleepRetry.reset()
        }
        let attemptsBefore = sleepNowAttempts
        // A command that never ended may still switch something on: it stays Lockjaw's to put
        // back (also for the next start, should the quit be cut short), marked before anything
        // else that takes time, and again at the end (a put-back clears the mark).
        if stopping { markStragglersAsOurs() }
        // Brightness first: with the lid shut the Mac may be told to sleep below.
        dimmer.restoreEverything()   // (the blackout's dark screen too)
        let settled = !stillRunning(Self.isSleepSwitch)
        if sleepDisabled {
            // (A command that hasn't ended may still switch sleep off: put it back anyway.)
            if Self.sleepIsOff || !settled {
                // With the lid already shut, the Mac is then told to sleep (not when docked).
                turnSleepBackOn(reason: "restore", force: true)
            } else {
                sleepDisabled = false   // already back on (someone else did it)
            }
        }
        if lowPowerSource != nil { restoreLowPower(force: true) }
        // A failed "sleep now" still waiting for its retry: tried once more now (or, on an
        // update quit, left for the new version), or nothing would sleep this shut Mac. Not
        // again if this put-back already tried one (that keeps it to Config.lidRestoreSteps).
        // Also when the work this put-back interrupted still owed a sleep now (sleepNowOwed).
        if sleepRetry.pending || sleepNowOwed, sleepNowAttempts == attemptsBefore {
            sleepIfStillShut(retrying: true)
        }
        if stopping { markStragglersAsOurs() }
    }

    /// Commands still running that switch something on: Lockjaw's records say so.
    private func markStragglersAsOurs() {
        stragglers.removeAll { !$0.process.isRunning }
        for (_, command) in stragglers {
            switch command {
            case .disableSleep(true): sleepDisabled = true
            case .lowPower(let source, true): lowPowerSource = source
            default: break
            }
        }
    }

    /// Lockjaw itself is quitting because the Mac logs out, restarts or shuts down.
    func systemIsQuitting() { systemGoingDownUntil = .distantFuture }

    /// Lockjaw is quitting only to open again (an update): a shut Mac is slept by the new
    /// version once it has opened (sleepOwedAfterUpdate), not in the middle of the swap.
    func noSleepOnQuit() {
        quittingForUpdate = true
        systemGoingDownUntil = .distantFuture
    }
    private var quittingForUpdate = false

    /// macOS said it will log out, restart or shut down (that can still be cancelled).
    func systemMayPowerOff() {
        systemGoingDownUntil = Date().addingTimeInterval(Config.powerOffCancelledAfterSeconds)
    }

    /// Whether a timed-out command of that kind is still running (ended ones are forgotten).
    private func stillRunning(_ matches: (PmsetCommand) -> Bool) -> Bool {
        stragglers.removeAll { !$0.process.isRunning }
        return stragglers.contains { matches($0.command) }
    }

    private static func isSleepSwitch(_ command: PmsetCommand) -> Bool {
        if case .disableSleep = command { return true }
        return false
    }

    private static func isLowPower(_ command: PmsetCommand) -> Bool {
        if case .lowPower = command { return true }
        return false
    }

    /// A quit (or kill signal) can arrive while pmset is still switching something: wait for
    /// it (and any stopped one) to end first, so what gets put back is what's really set.
    private func waitForCommandsInFlight() {
        if let running = inFlight, !Self.waitForEnd(running.process, upTo: Config.lidCommandTimeout) {
            stragglers.append(running)
        }
        for straggler in stragglers { _ = Self.waitForEnd(straggler.process, upTo: 0) }
    }

    /// Waits up to `seconds` for a command to end; past that it's stopped and given
    /// lidCommandKillWaitSeconds more. False: it still hadn't ended.
    private static func waitForEnd(_ process: Process, upTo seconds: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(seconds)
        while process.isRunning, Date() < deadline { usleep(Config.lidCommandPollMicroseconds) }
        guard process.isRunning else { return true }
        process.terminate()
        let killDeadline = Date().addingTimeInterval(Config.lidCommandKillWaitSeconds)
        while process.isRunning, Date() < killDeadline { usleep(Config.lidCommandPollMicroseconds) }
        return !process.isRunning
    }

    /// At start: a crash or force-quit may have left lid-close sleep off, Low Power Mode on or
    /// the screen dark; put them back.
    func undoLeftovers() {
        dimmer.restoreLeftover()
        if UserDefaults.standard.bool(forKey: SettingsKeys.sleepOwedAfterUpdate) {
            UserDefaults.standard.removeObject(forKey: SettingsKeys.sleepOwedAfterUpdate)
            log.notice("lid.sleepnow owed-after-update")
            sleepIfStillShut()   // only if the lid is still shut, it isn't docked and sleep is on
        }
        guard sleepDisabled || lowPowerSource != nil else { return }
        log.notice("lid.leftover sleepOff=\(self.sleepDisabled, privacy: .public) lowPower=\(self.lowPowerSource != nil, privacy: .public)")
        restoreAll()
    }

    private func turnSleepBackOn(reason: String, force: Bool = false) {
        // Owed from here: a quit that runs while this waits on pmset (a kill signal's put-back
        // runs inside that wait) sends the sleep now this would have.
        sleepNowOwed = true
        guard run(.disableSleep(false), force: force) else {
            sleepNowOwed = false
            restoreFailed = true
            return
        }
        sleepDisabled = false
        restoreFailed = false
        log.notice("lid.sleep on reason=\(reason, privacy: .public)")
        sleepIfStillShut()
    }

    /// Lid-close sleep fires only when the lid closes; turned back on with the lid already shut,
    /// the Mac has to be told to sleep (unless it's docked, something else keeps sleep off, or
    /// the Mac is going down anyway). Low Power Mode and the brightness are put back first.
    /// The lid is read fresh each time: those steps can take seconds, and it may open meanwhile.
    /// `retrying`: a waiting retry (SleepNowRetry) that's due; otherwise a new attempt.
    private func sleepIfStillShut(retrying: Bool = false) {
        if !retrying { sleepRetry.reset() }
        // Still owed while this waits on pmset (see turnSleepBackOn); settled once it returns.
        sleepNowOwed = true
        defer { sleepNowOwed = false }
        func stillShut() -> Bool {
            !systemGoingDown && LidRules.shouldSleepNow(lidClosed: Self.isLidClosed, lidCausesSleep: Self.lidCausesSleep,
                                                        sleepStillOff: Self.sleepIsOff)
        }
        func shutNow() -> Bool {
            LidRules.shouldSleepNow(lidClosed: Self.isLidClosed, lidCausesSleep: Self.lidCausesSleep,
                                    sleepStillOff: Self.sleepIsOff)
        }
        guard shutNow() else { return }
        guard !systemGoingDown else {
            // Going down anyway, but that can be cancelled (or it's an update that opens again):
            // the sleep stays owed, or nothing would ever sleep this shut Mac.
            if quittingForUpdate {
                UserDefaults.standard.set(true, forKey: SettingsKeys.sleepOwedAfterUpdate)
            } else if let until = systemGoingDownUntil, until != .distantFuture {
                sleepRetry.wait(until: until)
            }
            log.notice("lid.sleepnow owed update=\(self.quittingForUpdate, privacy: .public)")
            return
        }
        restoreLowPower(force: true)
        dimmer.restore()
        guard stillShut() else { return }
        // (Paced by SleepNowRetry, so it runs every time it's called.)
        sleepNowAttempts += 1
        if run(.sleepNow, force: true) {
            sleepRetry.reset()
        } else {
            sleepRetry.failed(now: Date(), retrySeconds: Config.lidRetrySeconds, maxTries: Config.lidSleepNowTries)
            log.error("lid.sleepnow failed tries=\(self.sleepRetry.tries, privacy: .public) retry=\(self.sleepRetry.pending, privacy: .public)")
        }
    }

    private func restoreLowPower(force: Bool = false) {
        guard let source = lowPowerSource else { return }
        if run(.lowPower(source, false), force: force) {
            lowPowerSource = nil
            lowPowerRestoreFailed = false
            log.notice("lid.lowpower off")
        } else if !stillRunning(Self.isLowPower), source == Self.sourceInUse, !ProcessInfo.processInfo.isLowPowerModeEnabled {
            // (macOS only says how it is for the source in use, so only then can this be known.)
            // Already off (someone ran the fix by hand): nothing left to undo.
            lowPowerSource = nil
            lowPowerRestoreFailed = false
            log.notice("lid.lowpower off-by-other")
        } else {
            lowPowerRestoreFailed = true
        }
    }

    /// Whether a command may run now (not waiting out lidRetrySeconds after a failure).
    private func mayRun(_ command: PmsetCommand) -> Bool {
        guard let next = retryAfter[command.sudoersLine] else { return true }
        return Date() >= next
    }

    /// `sudo -n pmset …`: works only with Lockjaw's rule installed (never asks for a password).
    /// A failed command waits `lidRetrySeconds` before it is tried again (others aren't held
    /// up); `force` tries anyway (quitting, the rule just changed).
    @discardableResult
    private func run(_ command: PmsetCommand, force: Bool = false) -> Bool {
        let key = command.sudoersLine
        let now = Date()
        if !force, let next = retryAfter[key], now < next { return false }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: PmsetCommand.sudo)
        process.arguments = command.sudoArguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        var ok = false
        inFlight = (process, command)
        defer { inFlight = nil }
        do {
            try process.run()
            // At most lidCommandTimeout: a stuck sudo must not freeze the app.
            let deadline = Date().addingTimeInterval(Config.lidCommandTimeout)
            while process.isRunning, Date() < deadline {
                RunLoop.current.run(mode: .default, before: Date().addingTimeInterval(Config.lidCommandSliceSeconds))
            }
            if process.isRunning {
                let ended = Self.waitForEnd(process, upTo: 0)
                if !ended { stragglers.append((process, command)) }
                log.error("lid.pmset timed-out args=\(command.arguments.joined(separator: " "), privacy: .public) ended=\(ended, privacy: .public)")
            } else {
                ok = process.terminationStatus == 0
            }
        } catch {
            log.error("lid.pmset start-failed error=\(error.localizedDescription, privacy: .public)")
        }
        if ok {
            retryAfter[key] = nil
        } else {
            retryAfter[key] = now.addingTimeInterval(Config.lidRetrySeconds)
            log.error("lid.pmset failed args=\(command.arguments.joined(separator: " "), privacy: .public)")
        }
        return ok
    }

    // MARK: Installing and removing the rule (asks for the admin password)

    /// Installs the sudoers rule. macOS shows its own admin password dialog.
    static func installRule() -> Bool {
        guard let command = LidRules.installCommand(user: NSUserName(), uid: getuid()) else {
            log.error("lid.rule refused reason=user-name")
            return false
        }
        let ok = runAsAdmin(command, prompt: "\(Config.appName) needs your admin password once to keep this Mac awake with the lid closed.")
        log.notice("lid.rule install ok=\(ok, privacy: .public)")
        return ok && isRuleInstalled
    }

    /// The rule was just added: anything waiting to retry may try again at once.
    func ruleChanged() {
        retryAfter.removeAll()
        restoreFailed = false
        lowPowerRestoreFailed = false
    }

    /// Removes the rule (lid-close sleep and Low Power Mode are put back first).
    func removeRule() -> Bool {
        retryAfter.removeAll()
        restoreAll()
        // Whatever couldn't be put back without the rule is put back in the same admin step.
        var undo: [PmsetCommand] = []
        if sleepDisabled, Self.sleepIsOff { undo.append(.disableSleep(false)) }
        if let source = lowPowerSource { undo.append(.lowPower(source, false)) }
        guard let command = LidRules.removeCommand(uid: getuid(), undoFirst: undo) else { return false }
        let ok = Self.runAsAdmin(command,
                                 prompt: "\(Config.appName) needs your admin password to remove its lid-closed rule.")
        log.notice("lid.rule remove ok=\(ok, privacy: .public) undone=\(undo.count, privacy: .public)")
        if ok {
            sleepDisabled = false
            lowPowerSource = nil
            restoreFailed = false
            lowPowerRestoreFailed = false
        }
        return ok && !Self.isRuleInstalled && !Self.legacyRuleExists
    }

    private static func runAsAdmin(_ command: String, prompt: String) -> Bool {
        var error: NSDictionary?
        NSAppleScript(source: LidRules.adminScript(command: command, prompt: prompt))?.executeAndReturnError(&error)
        if let error { log.error("lid.admin failed code=\(String(describing: error[NSAppleScript.errorNumber]), privacy: .public)") }
        return error == nil
    }
}
