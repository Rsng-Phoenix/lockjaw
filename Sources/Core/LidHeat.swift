import Foundation

/// The Mac's heat level, as macOS reports it (ProcessInfo.thermalState).
enum HeatLevel: Int, Comparable {
    case normal = 0, fair, serious, critical
    static func < (lhs: HeatLevel, rhs: HeatLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var logName: String {
        switch self {
        case .normal: return "normal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        }
    }
}

/// The owner's lid-closed and heat switches (Settings → Lid & Heat). "On battery" only
/// counts together with "on the charger" (it is the "also on battery" switch).
struct LidSwitches: Equatable {
    var stayAwakeOnCharger = false
    var stayAwakeOnBattery = false
    var slowDownWhenHot = true
    var sleepWhenHot = true
    /// Also on the charger (on by default). Off: on the charger a shut Mac keeps running at
    /// full speed however warm it gets, short of very hot (the owner's choice).
    var sleepWhenHotOnCharger = true

    /// The settings' defaults: lid-closed mode off, heat protection on.
    static let defaults = LidSwitches()
}

/// The power source a Low Power Mode change is made for (`pmset -c` / `-b`), so the
/// owner's own setting for the other source is never touched.
enum PowerSource: String {
    case charger = "c", battery = "b"
}

/// The only `pmset` commands Lockjaw runs, and the only ones its sudoers rule allows: one
/// list makes both, so they can never drift apart.
enum PmsetCommand: Equatable {
    case disableSleep(Bool)
    case lowPower(PowerSource, Bool)
    case sleepNow

    static let executable = "/usr/bin/pmset"
    static let sudo = "/usr/bin/sudo"

    static let all: [PmsetCommand] = [
        .disableSleep(false), .disableSleep(true),
        .lowPower(.charger, false), .lowPower(.charger, true),
        .lowPower(.battery, false), .lowPower(.battery, true),
        .sleepNow,
    ]

    var arguments: [String] {
        switch self {
        case .disableSleep(let on): return ["-a", "disablesleep", on ? "1" : "0"]
        case .lowPower(let source, let on): return ["-\(source.rawValue)", "lowpowermode", on ? "1" : "0"]
        case .sleepNow: return ["sleepnow"]
        }
    }

    var sudoersLine: String { ([Self.executable] + arguments).joined(separator: " ") }
    /// What Lockjaw runs: `sudo -n pmset …` (never asks for a password).
    var sudoArguments: [String] { ["-n", Self.executable] + arguments }
}

/// Heat over time: "hot" starts at serious and only ends after the Mac has stayed cooler for
/// a while, so Low Power Mode doesn't flip on and off and the sleep timer can't be dodged.
/// Once it has been critical, it stays "too hot" until it has cooled down too. The slow-down
/// time counts from when the Mac was first hot with the lid shut by Lockjaw (`shutHotSince`),
/// so Low Power Mode (on battery) gets the rest of that time before a sleep; on the charger it's
/// the same short grace (with "sleep when hot on the charger too" on), without slowing the Mac.
struct HeatTracker: Equatable {
    private(set) var hotSince: Date?
    private(set) var shutHotSince: Date?
    private(set) var coolSince: Date?
    private(set) var wasCritical = false

    var isHot: Bool { hotSince != nil }

    /// `shut`: the lid is shut and it's Lockjaw keeping the Mac awake.
    mutating func note(_ heat: HeatLevel, shut: Bool = false, now: Date, coolDownSeconds: TimeInterval) {
        if heat >= .serious {
            if hotSince == nil { hotSince = now }
            if shut && shutHotSince == nil { shutHotSince = now }
            if heat == .critical { wasCritical = true }
            coolSince = nil
            return
        }
        guard hotSince != nil else { return }
        if coolSince == nil { coolSince = now }
        if let coolSince, now.timeIntervalSince(coolSince) >= coolDownSeconds {
            hotSince = nil
            shutHotSince = nil
            self.coolSince = nil
            wasCritical = false
        }
    }
}

/// What closing the lid does right now while Lockjaw keeps the Mac awake (shown in the menu).
enum ClosedLidStatus: Equatable {
    /// Lid-closed mode is off, nothing is being kept awake, or the Mac has no lid.
    case notInUse
    case staysAwake
    case sleepsRuleMissing
    case sleepsTooHot
    /// On battery with "Also on battery" off.
    case sleepsOnBattery
    case sleepsBatteryLow
    /// Wanted, but sleep isn't switched off yet (the command failed or is still being tried).
    case sleepsNotSwitchedYet

    var menuText: String? {
        switch self {
        case .notInUse: return nil
        case .staysAwake: return "Lid closed: Mac stays awake"
        case .sleepsRuleMissing: return "Lid closed: Mac sleeps (system rule missing, see Settings)"
        case .sleepsTooHot: return "Lid closed: Mac sleeps (too hot)"
        case .sleepsOnBattery: return "Lid closed: Mac sleeps (on battery; turn on \"Also on battery\")"
        case .sleepsBatteryLow: return "Lid closed: Mac sleeps (battery low)"
        case .sleepsNotSwitchedYet: return "Lid closed: Mac sleeps (sleep isn't switched off yet; retrying)"
        }
    }
}

/// What to do with system sleep this moment.
enum SleepAction: Equatable {
    case none
    /// Switch it off (Lockjaw then owns that change).
    case turnOff
    /// Switch Lockjaw's own change back.
    case turnBackOn
    /// Someone else already switched it back on: Lockjaw's change is gone, just forget it.
    case forget
}

/// When macOS's "sleep when the lid closes" is switched off, and when Low Power Mode helps.
/// Lid-closed mode only runs while Lockjaw is keeping the Mac awake anyway, and never past
/// the heat or battery limits.
enum LidRules {
    /// Whether the Mac is too hot to keep awake with the lid closed. Critical always is (until
    /// cooled down). Hot with the lid shut is too hot at once without "slow down", or after
    /// `slowDownSeconds` with it (on battery Low Power Mode gets that long to cool it; on the
    /// charger it's a grace without slowing down); with the lid open
    /// it isn't (nothing is cooled less). With "sleep when hot" off, never.
    /// On the charger: only with "also on the charger" on, and always after the same grace
    /// (nothing slows the Mac there, so the slow-down switch doesn't shorten it). Very hot
    /// always counts.
    static func tooHot(heat: HeatLevel, tracker: HeatTracker, now: Date, switches: LidSwitches,
                       slowDownSeconds: TimeInterval, onBattery: Bool) -> Bool {
        guard switches.sleepWhenHot else { return false }
        if heat == .critical || tracker.wasCritical { return true }
        if !onBattery && !switches.sleepWhenHotOnCharger { return false }
        guard let shutHotSince = tracker.shutHotSince else { return false }
        guard switches.slowDownWhenHot || !onBattery else { return true }
        return now.timeIntervalSince(shutHotSince) >= slowDownSeconds
    }

    /// Whether lid-close sleep should be off right now.
    static func keepAwakeWithLidClosed(keepingAwake: Bool, onCharger: Bool, batteryLow: Bool,
                                       tooHot: Bool, switches: LidSwitches) -> Bool {
        guard keepingAwake, !tooHot, switches.stayAwakeOnCharger else { return false }
        if onCharger { return true }
        return switches.stayAwakeOnBattery && !batteryLow
    }

    /// What closing the lid does right now, for the menu (same rule as keepAwakeWithLidClosed,
    /// plus the reason when it sleeps).
    /// What macOS has now comes first: with sleep off (by Lockjaw, or another app, or not yet
    /// put back) or docked, a closed lid keeps the Mac awake whatever lid-closed mode wants.
    /// Otherwise, with lid-closed mode on, the reason it would sleep.
    static func closedLidStatus(hasLid: Bool, keepingAwake: Bool, ruleInstalled: Bool, onCharger: Bool,
                                batteryLow: Bool, tooHot: Bool, switches: LidSwitches,
                                sleepIsOff: Bool, docked: Bool) -> ClosedLidStatus {
        guard hasLid, keepingAwake else { return .notInUse }
        if sleepIsOff || docked { return .staysAwake }
        guard switches.stayAwakeOnCharger else { return .notInUse }
        if !ruleInstalled { return .sleepsRuleMissing }
        if tooHot { return .sleepsTooHot }
        if !onCharger {
            if !switches.stayAwakeOnBattery { return .sleepsOnBattery }
            if batteryLow { return .sleepsBatteryLow }
        }
        return .sleepsNotSwitchedYet
    }

    /// Whether to turn Low Power Mode on: only on battery, while the lid is shut and it's
    /// Lockjaw that keeps the Mac awake. Never with the lid open (someone is using it), on the
    /// charger (full speed is fine there), nor when docked to a display.
    static func wantsLowPower(keepingAwakeShut: Bool, onBattery: Bool, tracker: HeatTracker,
                              switches: LidSwitches) -> Bool {
        keepingAwakeShut && onBattery && switches.slowDownWhenHot && tracker.isHot
    }

    /// Docked: on power with an external display on, where macOS keeps a shut Mac awake itself.
    static func isDocked(onCharger: Bool, externalDisplay: Bool) -> Bool { onCharger && externalDisplay }

    /// `wanted`: lid-closed mode should run. `ours`: Lockjaw switched sleep off. `sleepIsOff`:
    /// sleep is off right now, by anyone. Lockjaw never touches a change that isn't its own.
    /// `commandRunning`: an earlier pmset was stopped but hasn't ended, so its change may still
    /// land; until it ends, what's set (and whose it is) isn't known, so nothing is done.
    static func sleepAction(wanted: Bool, ours: Bool, sleepIsOff: Bool, commandRunning: Bool = false) -> SleepAction {
        if commandRunning { return .none }
        if ours && !sleepIsOff { return .forget }
        if wanted && !ours && !sleepIsOff { return .turnOff }
        if !wanted && ours { return .turnBackOn }
        return .none
    }

    /// After lid-close sleep is turned back on with the lid already shut, the Mac must be
    /// told to sleep — but only if macOS itself would (`lidCausesSleep`: not docked to an
    /// external display on power, where a shut Mac stays awake anyway and someone may use it).
    static func shouldSleepNow(lidClosed: Bool, lidCausesSleep: Bool, sleepStillOff: Bool) -> Bool {
        lidClosed && lidCausesSleep && !sleepStillOff
    }

    /// A macOS short user name safe to write into the rule: starts with a letter or
    /// underscore; letters, digits, dot, dash, underscore; never sudoers' "ALL".
    static func isSafeUserName(_ name: String) -> Bool {
        guard let first = name.first, first.isASCII, first.isLetter || first == "_",
              name.count <= 64, name.uppercased() != "ALL" else { return false }
        return name.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || "._-".contains($0)) }
    }

    /// One rule file per macOS account, named by the account's number (unique, and no dot:
    /// sudo skips files whose names contain one).
    static func sudoersFile(uid: UInt32) -> String? {
        guard uid > 0 else { return nil }
        return Config.sudoersFolder + "/" + Config.sudoersFilePrefix + String(uid)
    }

    /// The rule's lines: exactly the commands in PmsetCommand.all, nothing else. The account
    /// is named by its number (#uid), never by name: sudo reads an all-capitals name as a
    /// group alias.
    static func sudoersLines(user: String, uid: UInt32) -> [String]? {
        guard isSafeUserName(user), uid > 0 else { return nil }
        return ["# Added by \(Config.appName) for lid-closed mode (account \(user)). Turning lid-closed mode off in \(Config.appName) removes this file.",
                "#\(uid) ALL=(root) NOPASSWD: " + PmsetCommand.all.map(\.sudoersLine).joined(separator: ", ")]
    }

    /// The root shell command that writes, checks and installs the rule. It builds the file
    /// itself (as root, in a private temp file), so no other program can swap it between the
    /// check and the install; `install -S` replaces it in one step. A rule file left by an
    /// early test build (one shared name) is removed in the same step.
    static func installCommand(user: String, uid: UInt32) -> String? {
        guard let lines = sudoersLines(user: user, uid: uid), let file = sudoersFile(uid: uid),
              !lines.joined().contains("'") else { return nil }
        let quoted = lines.map { "'\($0)'" }.joined(separator: " ")
        return "umask 077; t=$(/usr/bin/mktemp /private/tmp/lockjaw.XXXXXX) || exit 1; "
            + "/usr/bin/printf '%s\\n' \(quoted) > \"$t\" && /usr/sbin/visudo -cf \"$t\" "
            + "&& /usr/bin/install -S -m 0440 -o root -g wheel \"$t\" '\(file)' && /bin/rm -f '\(Config.legacySudoersFile)'; "
            + "s=$?; /bin/rm -f \"$t\"; exit $s"
    }

    /// Removes this account's rule (and the early test build's one). `undoFirst`: changes of
    /// Lockjaw's own that couldn't be put back without the rule are put back in the same step.
    static func removeCommand(uid: UInt32, undoFirst: [PmsetCommand] = []) -> String? {
        guard let file = sudoersFile(uid: uid) else { return nil }
        // "&&": if an undo fails, the rule stays (and the step reports failure), so the
        // records of what to undo aren't dropped while the Mac is still changed.
        let undo = undoFirst.map { $0.sudoersLine + " && " }.joined()
        return undo + "/bin/rm -f '\(file)' '\(Config.legacySudoersFile)'"
    }

    /// An AppleScript that runs a shell command as root (macOS asks for the admin password).
    /// The command and prompt are escaped for an AppleScript string.
    static func adminScript(command: String, prompt: String) -> String {
        func escaped(_ text: String) -> String {
            text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        }
        return "do shell script \"\(escaped(command))\" with prompt \"\(escaped(prompt))\" with administrator privileges"
    }
}

/// A failed "sleep now" with the lid shut (lid-close sleep won't fire again for a lid that's
/// already shut): tried again `retrySeconds` apart, at most `maxTries` times in all, until it
/// works, the lid opens, the Mac docks or it's kept awake again.
struct SleepNowRetry: Equatable {
    private(set) var tries = 0
    private(set) var nextTry: Date?

    /// A retry is waiting.
    var pending: Bool { nextTry != nil }

    /// The waiting retry may run now.
    func due(now: Date) -> Bool {
        guard let nextTry else { return false }
        return now >= nextTry
    }

    /// A try failed: the next one waits, unless that was the last.
    mutating func failed(now: Date, retrySeconds: TimeInterval, maxTries: Int) {
        tries += 1
        nextTry = tries < maxTries ? now.addingTimeInterval(retrySeconds) : nil
    }

    /// Not now (the Mac may be going down; that can still be cancelled): asked again at `date`,
    /// without counting a try.
    mutating func wait(until date: Date) { nextTry = date }

    /// It worked, or no sleep is owed any more (also: a new attempt starts from here).
    mutating func reset() { self = SleepNowRetry() }
}
