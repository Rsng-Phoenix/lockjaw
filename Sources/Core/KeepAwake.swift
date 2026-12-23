import Foundation

/// How much of the Mac is kept awake (higher keeps more awake).
enum AwakeLevel: Int, Comparable {
    /// The Mac follows its own Battery / Energy settings.
    case none = 0
    /// The Mac stays awake (jobs keep running); the display may still turn off.
    case system = 1
    /// The Mac and its display stay awake.
    case display = 2

    static func < (lhs: AwakeLevel, rhs: AwakeLevel) -> Bool { lhs.rawValue < rhs.rawValue }

    var logName: String {
        switch self {
        case .none: return "none"
        case .system: return "system"
        case .display: return "display"
        }
    }
}

/// The while-locked setting (Settings → Keep Awake: "Keep the Mac awake while locked" and
/// "Let the display turn off while locked").
enum LockedAwakeMode: String {
    case followMac
    case macOnly
    case displayOn

    var level: AwakeLevel {
        switch self {
        case .followMac: return .none
        case .macOnly: return .system
        case .displayOn: return .display
        }
    }
}

/// A Keep Awake session from the menu: until a time (Date.distantFuture = indefinitely),
/// while an app runs, or while a file is still downloading.
enum AwakeSession: Equatable {
    case until(Date)
    case whileAppRunning(bundleID: String, name: String)
    case whileDownloading(path: String)
}

/// Which Keep Awake menu choice started the session (the menu's title and its tick).
enum AwakeChoice: Equatable {
    case indefinitely
    /// A ready-made length from the Minutes or Hours menu.
    case length(minutes: Int)
    case untilTime
    case custom(minutes: Int)
    case whileApp
    case whileDownloading
}

/// What Settings' "Keep awake" picker offers: the menu's choices, in the menu's order.
enum AwakeStartChoice: Hashable {
    case indefinitely
    case length(minutes: Int)
    case untilTime
    case custom
    case whileApp
    case whileDownloading

    /// In groups, as the menu shows them: indefinitely · minutes · hours · the rest.
    static var groups: [[AwakeStartChoice]] {
        [[.indefinitely],
         Config.keepAwakeMinuteChoices.map { .length(minutes: $0) },
         Config.keepAwakeHourChoices.map { .length(minutes: $0 * 60) },
         [.untilTime, .custom, .whileApp, .whileDownloading]]
    }

    static var all: [AwakeStartChoice] { groups.flatMap { $0 } }

    /// The picker's words ("For 30 minutes", "Until a time…").
    var title: String {
        switch self {
        case .indefinitely: return "Indefinitely"
        case .length(let minutes): return "For \(AwakeText.length(minutes: minutes))"
        case .untilTime: return "Until a time…"
        case .custom: return "Custom…"
        case .whileApp: return "While an app is running"
        case .whileDownloading: return "While a file is downloading…"
        }
    }
}

/// Keep Awake in words, for the menu. `clock` writes a time of day ("9:30 PM").
enum AwakeText {
    /// "45 min", "1 h", "2 h 30 min".
    static func length(minutes: Int) -> String {
        if minutes < 60 { return "\(minutes) min" }
        let hours = minutes / 60, rest = minutes % 60
        return rest == 0 ? "\(hours) h" : "\(hours) h \(rest) min"
    }

    /// "47 min left", "1 h left", "2 h 5 min left"; a part-minute counts as a whole one.
    static func timeLeft(_ seconds: TimeInterval) -> String {
        "\(length(minutes: max(1, Int((seconds / 60).rounded(.up))))) left"
    }

    /// What keeps the Mac awake (the menu's Keep Awake line).
    static func sessionLine(_ session: AwakeSession, now: Date, clock: (Date) -> String) -> String {
        switch session {
        case .until(let date) where date == KeepAwakeRules.untilTurnedOff:
            return "Keeping awake until you turn it off"
        case .until(let date):
            return "Keeping awake · \(timeLeft(date.timeIntervalSince(now))) (until \(clock(date)))"
        case .whileAppRunning(_, let name):
            return "Keeping awake while \(name) runs"
        case .whileDownloading(let path):
            return "Keeping awake while \((path as NSString).lastPathComponent) downloads"
        }
    }

    /// The Keep Awake menu's title: the running choice, or plain "Keep Awake".
    static func menuTitle(choice: AwakeChoice?, session: AwakeSession?, clock: (Date) -> String) -> String {
        guard let choice, let session else { return "Keep Awake" }
        switch (choice, session) {
        case (.indefinitely, _): return "Keep Awake: Indefinitely"
        case (.length(let minutes), _), (.custom(let minutes), _):
            return "Keep Awake: For \(length(minutes: minutes))"
        case (.untilTime, .until(let date)): return "Keep Awake: Until \(clock(date))"
        case (.whileApp, .whileAppRunning(_, let name)): return "Keep Awake: While \(name) Runs"
        case (.whileDownloading, .whileDownloading(let path)):
            return "Keep Awake: While \((path as NSString).lastPathComponent) Downloads"
        default: return "Keep Awake: On"
        }
    }
}

/// Why a Keep Awake session ended (also its log word).
enum AwakeEnd: String {
    case timeUp = "time-up", appQuit = "app-quit", downloadDone = "download-done"
    case lowBattery = "low-battery", turnedOff = "turned-off"
}

/// A downloading file's size and last change (some tools set the full size first).
struct FileState: Equatable {
    var size: Int64
    var modified: Date?
}

/// Watches a downloading file: it's still going while it exists and its size or date changed
/// within the quiet time. It's read only every few seconds (see Config).
struct DownloadWatch: Equatable {
    private(set) var last: FileState?
    private(set) var lastChange: Date

    init(now: Date) { lastChange = now }

    /// Notes the file now (nil = it's gone) and says whether the download still goes.
    mutating func note(_ state: FileState?, now: Date, quietSeconds: TimeInterval) -> Bool {
        if let state, state != last {
            last = state
            lastChange = now
        }
        return KeepAwakeRules.downloadStillGoing(exists: state != nil, lastChange: lastChange, now: now,
                                                 quietSeconds: quietSeconds)
    }
}

enum KeepAwakeRules {
    /// "Indefinitely": until turned off.
    static let untilTurnedOff = Date.distantFuture

    /// The next time the clock shows hour:minute (today if still ahead, otherwise tomorrow).
    static func nextTime(hour: Int, minute: Int, after now: Date, calendar: Calendar) -> Date? {
        guard (0...23).contains(hour), (0...59).contains(minute) else { return nil }
        return calendar.nextDate(after: now, matching: DateComponents(hour: hour, minute: minute, second: 0),
                                 matchingPolicy: .nextTime)
    }

    /// A download is still going while its file exists and kept changing within quietSeconds.
    /// Browsers rename the file when done (.crdownload, .download, .part), so it disappears.
    static func downloadStillGoing(exists: Bool, lastChange: Date, now: Date,
                                   quietSeconds: TimeInterval) -> Bool {
        exists && now.timeIntervalSince(lastChange) < quietSeconds
    }

    static func isActive(until: Date?, now: Date) -> Bool { Timing.isActive(until: until, now: now) }

    static func minutes(fromTyped text: String) -> Int? {
        Timing.minutes(fromTyped: text, max: Config.keepAwakeMaxMinutes)
    }

    /// Why a session is over now, or nil while it goes on. Low battery ends any session.
    static func endReason(_ session: AwakeSession, now: Date, appRunning: Bool,
                          downloadGoing: Bool, batteryLow: Bool) -> AwakeEnd? {
        if batteryLow { return .lowBattery }
        switch session {
        case .until(let date): return isActive(until: date, now: now) ? nil : .timeUp
        case .whileAppRunning: return appRunning ? nil : .appQuit
        case .whileDownloading: return downloadGoing ? nil : .downloadDone
        }
    }

    /// What to keep awake now: the most that the lock setting or a Keep Awake session asks for,
    /// or nothing while the battery is low (and the owner wants it to stop then).
    static func level(locked: Bool, lockedMode: LockedAwakeMode, sessionActive: Bool,
                      allowDisplaySleep: Bool, batteryLow: Bool = false) -> AwakeLevel {
        guard !batteryLow else { return .none }
        let fromLock = locked ? lockedMode.level : .none
        let fromSession: AwakeLevel = sessionActive ? (allowDisplaySleep ? .system : .display) : .none
        return max(fromLock, fromSession)
    }

    /// Low battery as the Keep Awake switch means it: only with "stop when low" on.
    static func batteryLow(stopOn: Bool, battery: (onBattery: Bool, percent: Int)?, threshold: Int) -> Bool {
        guard stopOn, let battery else { return false }
        return batteryTooLow(onBattery: battery.onBattery, percent: battery.percent, threshold: threshold)
    }

    /// Low battery is holding off the while-locked keep-awake (shown in the menu, locked or not).
    static func lockedAwakePaused(mode: LockedAwakeMode, batteryLow: Bool) -> Bool {
        batteryLow && mode != .followMac
    }

    /// A Keep Awake session stops when running on battery below the threshold
    /// (never on power, never on a Mac without a battery).
    static func batteryTooLow(onBattery: Bool, percent: Int?, threshold: Int) -> Bool {
        guard onBattery, let percent else { return false }
        return percent < threshold
    }
}
