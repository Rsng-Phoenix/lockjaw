// Logic checks for Lockjaw's core (no keyboard, no screen needed).
// Run: ./build.sh --checks
import CoreGraphics
import Foundation

var failures = 0
var passed = 0

func check(_ name: String, _ condition: Bool) {
    if condition {
        passed += 1
    } else {
        failures += 1
        print("FAIL  \(name)")
    }
}

// US-layout key codes for the test password "wolf2026"
let keyW: UInt16 = 13, keyO: UInt16 = 31, keyL: UInt16 = 37, keyF: UInt16 = 3
let key2: UInt16 = 19, key0: UInt16 = 29, key6: UInt16 = 22
let keyA: UInt16 = 0, keyX: UInt16 = 7

func add(_ code: UInt16, shift: Bool = false) -> KeyAction {
    KeyEntry.action(keyCode: code, shift: shift, command: false, control: false, isRepeat: false)
}

let password: [KeyToken] = [keyW, keyO, keyL, keyF, key2, key0, key2, key6]
    .map { KeyToken(keyCode: $0, shift: false) }
let record = try PasswordHasher.makeRecord(for: password)

func typeAll(_ matcher: PasswordMatcher, _ actions: [KeyAction]) -> Bool {
    var unlocked = false
    for action in actions where matcher.handle(action) { unlocked = true }
    return unlocked
}
let passwordKeys = password.map { add($0.keyCode) }

// --- KeyEntry
check("delete removes last", add(KeyCodes.delete) == .removeLast)
check("return submits", add(KeyCodes.returnKey) == .submit)
check("escape cancels", add(KeyCodes.escape) == .cancel)
check("tab ignored", add(KeyCodes.tab) == .ignore)
check("F5 (96) ignored", add(96) == .ignore)
check("arrow (123) ignored", add(123) == .ignore)
check("command+key ignored",
      KeyEntry.action(keyCode: keyA, shift: false, command: true, control: false,
                      isRepeat: false) == .ignore)
check("key repeat ignored",
      KeyEntry.action(keyCode: keyA, shift: false, command: false, control: false,
                      isRepeat: true) == .ignore)
check("shift is part of the key", add(keyA, shift: true) != add(keyA))
check("number pad key accepted", add(83) == .add(KeyToken(keyCode: 83, shift: false)))

// --- PasswordMatcher
check("exact password unlocks", typeAll(PasswordMatcher(record: record), passwordKeys))
check("password after other keys unlocks",
      typeAll(PasswordMatcher(record: record), [add(keyA), add(keyX), add(keyA)] + passwordKeys))
check("typo then delete then rest unlocks",
      typeAll(PasswordMatcher(record: record),
              Array(passwordKeys[0..<3]) + [add(keyX), add(KeyCodes.delete)]
                  + Array(passwordKeys[3...])))
check("typo kept does not unlock",
      !typeAll(PasswordMatcher(record: record),
               Array(passwordKeys[0..<3]) + [add(keyX)] + Array(passwordKeys[3...])))
check("first 7 keys do not unlock",
      !typeAll(PasswordMatcher(record: record), Array(passwordKeys.dropLast())))
check("shifted password does not unlock",
      !typeAll(PasswordMatcher(record: record), password.map { add($0.keyCode, shift: true) }))
check("empty input does not unlock", !typeAll(PasswordMatcher(record: record), []))
check("deletes on empty memory are harmless",
      typeAll(PasswordMatcher(record: record),
              [add(KeyCodes.delete), add(KeyCodes.delete)] + passwordKeys))
let noise = Array(repeating: add(keyA), count: Config.typedKeyMemory * 3)
check("password after long noise still unlocks",
      typeAll(PasswordMatcher(record: record), noise + passwordKeys))
let cleared = PasswordMatcher(record: record)
_ = typeAll(cleared, Array(passwordKeys[0..<4]))
cleared.clear()
check("clear forgets earlier keys", !typeAll(cleared, Array(passwordKeys[4...])))

// --- PasswordHasher
let again = try PasswordHasher.makeRecord(for: password)
check("same password, new salt, different hash", again.hash != record.hash)
check("record stores length, not keys", record.length == 8 && record.hash.count == 32)
check("record survives save/load",
      (try? JSONDecoder().decode(PasswordRecord.self,
                                 from: JSONEncoder().encode(record))) == record)
check("empty hashes never equal", !PasswordHasher.constantTimeEqual(Data(), Data()))
let start = Date()
for _ in 0..<20 { _ = PasswordHasher.matches(password, record: record) }
let perKeyMs = Date().timeIntervalSince(start) / 20 * 1000
print("hash check per key: \(String(format: "%.1f", perKeyMs)) ms")
check("hash check under 20 ms per key",
      perKeyMs < 20)

// --- InputRules
check("hardware = pid 0", InputRules.isHardware(sourcePID: 0))
check("remote / agent input passes", !InputRules.isHardware(sourcePID: 4242))
let button = CGRect(x: 100, y: 100, width: 64, height: 64)
check("click on fingerprint button passes",
      InputRules.decideMouseButton(at: CGPoint(x: 130, y: 130), allowedRects: [button]) == .pass)
check("click elsewhere blocked",
      InputRules.decideMouseButton(at: CGPoint(x: 10, y: 10), allowedRects: [button]) == .block)
check("click with no allowed areas blocked",
      InputRules.decideMouseButton(at: .zero, allowedRects: []) == .block)
func special(_ keyType: Int) -> InputDecision {
    InputRules.decideSystemDefined(subtype: 8, data1: (keyType << 16) | (0x0A << 8))
}
for (name, keyType) in [("volume up", 0), ("volume down", 1), ("brightness up", 2),
                        ("brightness down", 3), ("mute", 7), ("play", 16), ("next", 17),
                        ("previous", 18)] {
    check("\(name) allowed", special(keyType) == .pass)
}
for (name, keyType) in [("caps lock", 4), ("power", 6), ("eject", 14),
                        ("keyboard light up", 21), ("keyboard light down", 22),
                        ("keyboard light toggle", 23)] {
    check("\(name) blocked", special(keyType) == .block)
}
check("other system-defined subtype blocked",
      InputRules.decideSystemDefined(subtype: 7, data1: 0) == .block)
let mask = InputRules.blockingMask
check("mask has key down", mask & (1 << 10) != 0)
check("mask has system-defined keys", mask & (1 << 14) != 0)
check("mask leaves mouse movement free", mask & (1 << 5) == 0)
check("every gesture type is in the mask",
      InputRules.gestureTypes.allSatisfy { mask & (CGEventMask(1) << CGEventMask($0)) != 0 })
check("scrolling is not treated as a gesture", !InputRules.gestureTypes.contains(22))
check("swipe and magnify are gestures",
      InputRules.gestureTypes.isSuperset(of: [RawEventType.swipe, RawEventType.magnify]))

// --- Shortest allowed password (3 keys)
let short = [keyA, keyX, keyF].map { KeyToken(keyCode: $0, shift: false) }
let shortRecord = try PasswordHasher.makeRecord(for: short)
check("minimum length is 3", Config.minimumPasswordLength == 3)
check("3-key password unlocks after noise",
      typeAll(PasswordMatcher(record: shortRecord),
              [add(keyW), add(keyO)] + short.map { add($0.keyCode) }))
check("2 of 3 keys do not unlock",
      !typeAll(PasswordMatcher(record: shortRecord), [add(keyA), add(keyX)]))

// --- Surprise
let apps = ["Zoho Mail", "Zoom", "Brave Browser", "Notes", "Visual Studio Code", "Xcode"]
check("search prefers names starting with the text",
      AppSearch.rank(apps, query: "zo", limit: 6) == ["Zoom", "Zoho Mail"])
check("search matches a later word", AppSearch.rank(apps, query: "mail", limit: 6) == ["Zoho Mail"])
check("word start ranks above inside a name", AppSearch.rank(apps, query: "cod", limit: 6)
      == ["Visual Studio Code", "Xcode"])
check("search matches inside a name", AppSearch.rank(apps, query: "ode", limit: 6)
      == ["Xcode", "Visual Studio Code"])
check("search ignores case and spaces", AppSearch.rank(apps, query: "  BRAVE ", limit: 6)
      == ["Brave Browser"])
check("empty search shows nothing", AppSearch.rank(apps, query: " ", limit: 6).isEmpty)
check("search respects the limit", AppSearch.rank(apps, query: "o", limit: 2).count == 2)
let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
let spot = CornerSpot.rect(screen: screen, size: 60)
check("corner spot is bottom-right", spot.contains(CGPoint(x: 1500, y: 975)))
check("corner spot misses the middle", !spot.contains(CGPoint(x: 756, y: 491)))
check("corner spot misses top-right", !spot.contains(CGPoint(x: 1500, y: 5)))
let second = CGRect(x: 1512, y: -200, width: 1920, height: 1080)
check("corner spot on a second screen",
      CornerSpot.rect(screen: second, size: 60).contains(CGPoint(x: 3420, y: 870)))
check("empty surprise text falls back", SurpriseText.display("  ") == Config.defaultSurpriseText)
check("custom surprise text kept", SurpriseText.display(" Nice try ") == "Nice try")
check("long surprise text cut", SurpriseText.display(String(repeating: "a", count: 200)).count
      == Config.surpriseTextMaxLength)

// --- Auto-lock wait
check("wait below 5 s raised to 5", IdleTime.clamp(1) == 5)
check("wait above 1 hour cut to 1 hour", IdleTime.clamp(99_999) == 3600)
check("wait in range kept", IdleTime.clamp(45) == 45)
check("45 s shown in seconds", IdleTime.naturalUnit(for: 45) == .seconds)
check("120 s shown in minutes", IdleTime.naturalUnit(for: 120) == .minutes)
check("90 s shown in seconds", IdleTime.naturalUnit(for: 90) == .seconds)
check("huge typed minutes don't overflow", IdleTime.seconds(amount: Int.max, unit: .minutes)
      == Config.idleSecondsRange.upperBound)
check("typed seconds kept in range", IdleTime.seconds(amount: 2, unit: .seconds)
      == Config.idleSecondsRange.lowerBound)
check("typed minutes become seconds", IdleTime.seconds(amount: 3, unit: .minutes) == 180)
check("describe seconds", IdleTime.describe(45) == "45 s")
check("describe minutes", IdleTime.describe(120) == "2 min")
check("describe mixed", IdleTime.describe(90) == "1 min 30 s")

// --- A release follows its press (no button or key left "stuck" after a lock)
var tracker = PressTracker()
check("release of a press made before the lock gets through", !tracker.shouldBlockButtonRelease(1))
tracker.buttonPressBlocked(0)
check("release of a blocked click is blocked", tracker.shouldBlockButtonRelease(0))
check("each blocked press blocks only one release", !tracker.shouldBlockButtonRelease(0))
tracker.keyPressBlocked(12, isRepeat: false)
check("release of a blocked key is blocked", tracker.shouldBlockKeyRelease(12))
tracker.keyPressBlocked(13, isRepeat: true)
check("a key held since before the lock still gets its release", !tracker.shouldBlockKeyRelease(13))
tracker.buttonPressBlocked(1)
tracker.reset()
check("a new lock starts with nothing held", !tracker.shouldBlockButtonRelease(1))
let control: UInt64 = 0x0004_0000
let shift: UInt64 = 0x0002_0000
check("letting go of Control is a release",
      InputRules.isModifierRelease(previousFlags: control, newFlags: 0))
check("pressing Control is not a release",
      !InputRules.isModifierRelease(previousFlags: 0, newFlags: control))
check("swapping Control for Shift is not a release",
      !InputRules.isModifierRelease(previousFlags: control, newFlags: shift))
check("letting go of one of two is a release",
      InputRules.isModifierRelease(previousFlags: control | shift, newFlags: shift))

// --- Power / Touch ID button starts Touch ID (data1: key type << 16 | state << 8)
check("power key press seen", InputRules.isPowerKeyPress(subtype: 8, data1: (6 << 16) | (0x0A << 8)))
check("power key release ignored", !InputRules.isPowerKeyPress(subtype: 8, data1: (6 << 16) | (0x0B << 8)))
check("power key subtype seen", InputRules.isPowerKeyPress(subtype: 1, data1: 0))
check("Touch ID button press seen", InputRules.isPowerKeyPress(subtype: 16, data1: 0))
check("a click is not the power key", !InputRules.isPowerKeyPress(subtype: 7, data1: 0))
check("volume is not the power key", !InputRules.isPowerKeyPress(subtype: 8, data1: (0 << 16) | (0x0A << 8)))
check("power key stays blocked", InputRules.decideSystemDefined(subtype: 8, data1: 6 << 16) == .block)

// --- Fake search: which apps it shows
check("all apps by default", SearchList.names(installed: ["Notes", "Zoho Mail"], onlyChosen: false,
                                              chosen: [], extras: []) == ["Notes", "Zoho Mail"])
check("only the picked apps", SearchList.names(installed: ["Notes", "Zoho Mail", "Brave"], onlyChosen: true,
                                               chosen: ["Brave", "Zoho Mail"], extras: []) == ["Zoho Mail", "Brave"])
check("added names are listed after apps", SearchList.names(installed: ["Notes"], onlyChosen: true,
                                                            chosen: [], extras: ["Trident"]) == ["Trident"])
check("blank and repeated names dropped", SearchList.names(installed: ["Notes"], onlyChosen: false,
                                                           chosen: [], extras: [" ", "notes", "Trident", "trident"])
      == ["Notes", "Trident"])
check("a picked app that was uninstalled is not shown", SearchList.names(installed: ["Notes"], onlyChosen: true,
                                                                         chosen: ["Gone"], extras: []).isEmpty)
check("README install command matches the app's",
      ((try? String(contentsOfFile: "README.md", encoding: .utf8)) ?? "").contains(Config.installCommand))

// --- Pausing auto-lock
let now = Date()
check("no pause by default", !Pause.isActive(until: nil, now: now))
check("pause holds before its end", Pause.isActive(until: now.addingTimeInterval(60), now: now))
check("pause ends on time", !Pause.isActive(until: now.addingTimeInterval(-1), now: now))
check("pause until resumed holds", Pause.isActive(until: Pause.untilResumed, now: now))
check("custom minutes read", Pause.minutes(fromTyped: " 45 ") == 45)
check("custom minutes refuse 0, too many and junk",
      Pause.minutes(fromTyped: "0") == nil && Pause.minutes(fromTyped: "99999") == nil
      && Pause.minutes(fromTyped: "1.5") == nil && Pause.minutes(fromTyped: "abc") == nil)

// --- Mouse movement setting (R3)
check("mouse movement counts when on",
      IdleRules.counts(RawEventType.mouseMoved, mouseMovementCounts: true))
check("mouse movement ignored when off",
      !IdleRules.counts(RawEventType.mouseMoved, mouseMovementCounts: false))
check("keys still count with mouse off",
      IdleRules.counts(RawEventType.keyDown, mouseMovementCounts: false))
check("clicks and scrolling still count with mouse off",
      IdleRules.counts(RawEventType.leftMouseDown, mouseMovementCounts: false)
      && IdleRules.counts(RawEventType.scrollWheel, mouseMovementCounts: false))
check("unrelated events never count", !IdleRules.counts(RawEventType.keyUp, mouseMovementCounts: true))
check("fallback leaves movement out when off",
      !IdleRules.countedTypes(mouseMovementCounts: false).contains(RawEventType.mouseMoved))
check("fallback keeps movement when on",
      IdleRules.countedTypes(mouseMovementCounts: true).contains(RawEventType.mouseMoved))

// --- Carrying settings over from the old "KeyLock" app (R2)
let oldSaved: [String: Any] = ["autoLock": false, "idleSeconds": 45, "surpriseText": "Nope",
                               "unrelated": 1]
let copied = SettingsMigration.valuesToCopy(old: oldSaved, new: [:])
check("old saved settings are copied",
      copied["autoLock"] as? Bool == false && copied["idleSeconds"] as? Int == 45
      && copied["surpriseText"] as? String == "Nope")
check("keys outside the settings list are not copied", copied["unrelated"] == nil)
check("old minutes-only setting is carried over",
      SettingsMigration.valuesToCopy(old: ["idleMinutes": 3], new: [:])["idleMinutes"] as? Int == 3)
check("nothing saved before means nothing copied",
      SettingsMigration.valuesToCopy(old: [:], new: [:]).isEmpty)
check("a value the new app already saved is never overwritten",
      SettingsMigration.valuesToCopy(old: ["autoLock": false], new: ["autoLock": true]).isEmpty)
check("running it again copies nothing",
      SettingsMigration.valuesToCopy(old: oldSaved, new: copied).isEmpty)

// --- Animation timelines (R13, R16): later parts never start before earlier ones end
for flies in [true, false] {
    let lock = LockTimeline(flies: flies)
    check("lock rings end after the last one starts (flies \(flies))",
          lock.ringsEnd > (lock.ringStarts.last ?? 0))
    check("lock pulse ends after the rings meet (flies \(flies))", lock.pulseEnd >= lock.ringsEnd)
    check("lock animation ends after every part (flies \(flies))",
          lock.end >= lock.ringsEnd && lock.end >= lock.pulseEnd && lock.end >= lock.landed)
    let unlock = UnlockTimeline(flies: flies)
    check("every unlock ring starts before the ripple ends (flies \(flies))",
          unlock.ringStarts.allSatisfy { $0 < unlock.end })
    check("every unlock ring has time to spread (flies \(flies))",
          unlock.ringStarts.indices.allSatisfy { unlock.duration(ofRingAt: $0) > 0.2 })
}
let flying = LockTimeline(flies: true)
check("glow leaves only once the rings have met", (flying.flightStart ?? 0) >= flying.ringsEnd)
check("corner lock appears when the glow lands",
      abs(flying.landed - ((flying.flightStart ?? 0) + Config.lockFlightSeconds)) < 0.0001)
check("without the corner lock nothing flies", LockTimeline(flies: false).flightStart == nil)
let unlockFly = UnlockTimeline(flies: true)
check("ripple starts when the glow reaches the centre", unlockFly.rippleStart == Config.unlockFlightSeconds)
check("no flight means the ripple starts at once", UnlockTimeline(flies: false).rippleStart == 0)

// --- Old password hash: what happens on start (R2)
check("no password yet → old one is read",
      PasswordMigration.shouldReadOld(declined: false, newItemExists: false))
check("already has a password → old one not even read",
      !PasswordMigration.shouldReadOld(declined: false, newItemExists: true))
check("owner said no before → not asked again",
      !PasswordMigration.shouldReadOld(declined: true, newItemExists: false))
check("old hash found → copied", PasswordMigration.step(old: .found) == .copy)
check("no old hash → nothing", PasswordMigration.step(old: .missing) == .nothing)
check("owner presses Deny → remembered", PasswordMigration.step(old: .refused(-25293)) == .markDeclined)
check("keychain locked → tried again next start",
      PasswordMigration.step(old: .refused(-25308)) == .retryLater)
// --- Only a real "no" stops the retries
check("Deny stops asking", KeychainRefusal.isOwnerRefusal(-25293))
check("Cancel stops asking", KeychainRefusal.isOwnerRefusal(-128))
check("a locked keychain is retried later", !KeychainRefusal.isOwnerRefusal(-25308))
check("a damaged item is retried later", !KeychainRefusal.isOwnerRefusal(-26275))

// --- Dragging with any button counts as use, even with mouse movement off (R3)
check("right-drag counts with mouse off",
      IdleRules.counts(RawEventType.rightMouseDragged, mouseMovementCounts: false))
check("other-button drag counts with mouse off",
      IdleRules.counts(RawEventType.otherMouseDragged, mouseMovementCounts: false))

// --- The app ID is written once in Info.plist and once in Config; they must match
let plist = NSDictionary(contentsOfFile: "Resources/Info.plist")
check("Info.plist app ID matches Config", plist?["CFBundleIdentifier"] as? String == Config.bundleID)
check("Info.plist name matches Config", plist?["CFBundleName"] as? String == Config.appName)

check("Info.plist executable matches Config", plist?["CFBundleExecutable"] as? String == Config.appName)
// install.sh has its own copy (a piped install has no Info.plist to read)
let installer = (try? String(contentsOfFile: "install.sh", encoding: .utf8)) ?? ""
func installerValue(_ name: String) -> String? {
    installer.split(separator: "\n").first { $0.hasPrefix("\(name)=\"") }
        .map { String($0.dropFirst(name.count + 2).prefix { $0 != "\"" }) }
}
check("install.sh app name matches", installerValue("APP_NAME") == Config.appName)
check("install.sh app ID matches", installerValue("BUNDLE_ID") == Config.bundleID)
check("install.sh old name matches", installerValue("LEGACY_APP_NAME") == Config.legacyAppName)
check("install.sh old ID matches", installerValue("LEGACY_BUNDLE_ID") == Config.legacyBundleID)
let builder = (try? String(contentsOfFile: "build.sh", encoding: .utf8)) ?? ""
check("quitting allows for every pmset step putting lid settings back can take (five counted, one spare)",
      Config.lidRestoreSteps >= 6)
do {
    // The updater compares this version with GitHub's tag: the three must say the same.
    let plistVersion = NSDictionary(contentsOfFile: "Resources/Info.plist")?["CFBundleShortVersionString"] as? String
    let changelog = (try? String(contentsOfFile: "CHANGELOG.md", encoding: .utf8)) ?? ""
    let released = changelog.components(separatedBy: "\n")
        .first { $0.hasPrefix("## ") && ($0.dropFirst(3).first?.isNumber ?? false) }
        .map { String($0.dropFirst(3).prefix { $0 != " " }) }
    let readme = (try? String(contentsOfFile: "README.md", encoding: .utf8)) ?? ""
    check("Info.plist's version is the newest released one in CHANGELOG and the README badge's",
          plistVersion != nil && released == plistVersion
          && readme.contains("badge/version-\(plistVersion ?? "?")-"))
}
check("quitting's time budget is every counted pmset step at its longest, plus earlier stopped ones",
      Config.lidRestoreWorstSeconds >= TimeInterval(Config.lidRestoreSteps) * (Config.lidCommandTimeout + Config.lidCommandKillWaitSeconds)
        + Config.lidStragglerAllowanceSeconds
      && Config.lidStragglerAllowanceSeconds > 0 && Config.lidCommandTimeout > 0)
do {
    // (Line breaks and indents count as one space, so re-wrapping the README can't break it.)
    let readmeText = ((try? String(contentsOfFile: "README.md", encoding: .utf8)) ?? "")
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
    check("heat timings are the ones the README gives",
          readmeText.contains("still hot \(Int(Config.heatSlowDownSeconds / 60)) minutes after that")
          && readmeText.contains("after \(Int(Config.heatCoolDownSeconds / 60)) minutes below hot")
          && Config.heatSlowDownSeconds > Config.heatCoolDownSeconds && Config.heatCoolDownSeconds > 0)
}
check("build.sh copies the in-app marks the app looks for",
      builder.contains("\(Config.markResourceDark).png") && builder.contains("\(Config.markResourceLight).png"))

check("update links point at the installer's repository",
      installerValue("REPO").map { Config.installCommand.contains($0) && Config.latestReleaseURL.contains($0) } == true)

// Keep Awake
check("awake: nothing asked = Mac's own settings",
      KeepAwakeRules.level(locked: false, lockedMode: .displayOn, sessionActive: false, allowDisplaySleep: false) == .none)
check("awake: locked follows the lock setting",
      KeepAwakeRules.level(locked: true, lockedMode: .followMac, sessionActive: false, allowDisplaySleep: false) == .none
      && KeepAwakeRules.level(locked: true, lockedMode: .macOnly, sessionActive: false, allowDisplaySleep: false) == .system
      && KeepAwakeRules.level(locked: true, lockedMode: .displayOn, sessionActive: false, allowDisplaySleep: false) == .display)
check("awake: a session keeps the display on unless display sleep is allowed",
      KeepAwakeRules.level(locked: false, lockedMode: .followMac, sessionActive: true, allowDisplaySleep: false) == .display
      && KeepAwakeRules.level(locked: false, lockedMode: .followMac, sessionActive: true, allowDisplaySleep: true) == .system)
check("awake: lock and session together keep the most awake",
      KeepAwakeRules.level(locked: true, lockedMode: .displayOn, sessionActive: true, allowDisplaySleep: true) == .display
      && KeepAwakeRules.level(locked: true, lockedMode: .macOnly, sessionActive: true, allowDisplaySleep: false) == .display)
check("awake: low battery only counts on battery",
      KeepAwakeRules.batteryTooLow(onBattery: true, percent: 19, threshold: 20)
      && !KeepAwakeRules.batteryTooLow(onBattery: true, percent: 20, threshold: 20)
      && !KeepAwakeRules.batteryTooLow(onBattery: false, percent: 5, threshold: 20)
      && !KeepAwakeRules.batteryTooLow(onBattery: true, percent: nil, threshold: 20))
check("awake: typed minutes", KeepAwakeRules.minutes(fromTyped: " 90 ") == 90
      && KeepAwakeRules.minutes(fromTyped: String(Config.keepAwakeMaxMinutes)) == Config.keepAwakeMaxMinutes
      && KeepAwakeRules.minutes(fromTyped: "0") == nil && KeepAwakeRules.minutes(fromTyped: "1.5") == nil
      && KeepAwakeRules.minutes(fromTyped: String(Config.keepAwakeMaxMinutes + 1)) == nil)
let soon = Date()
check("awake: a session runs until its end", KeepAwakeRules.isActive(until: soon.addingTimeInterval(60), now: soon)
      && !KeepAwakeRules.isActive(until: soon, now: soon) && !KeepAwakeRules.isActive(until: nil, now: soon)
      && KeepAwakeRules.isActive(until: KeepAwakeRules.untilTurnedOff, now: soon))
check("awake: while locked, the Mac's own settings by default", Config.defaultLockedAwakeMode == .followMac)
check("awake: low battery keeps nothing awake",
      KeepAwakeRules.level(locked: true, lockedMode: .displayOn, sessionActive: true, allowDisplaySleep: false,
                           batteryLow: true) == .none)
check("awake: default low-battery level is one of the choices",
      Config.keepAwakeLowBatteryChoices.contains(Config.keepAwakeLowBatteryPercent))
check("fake search is off by default", !Config.defaultSurpriseEnabled)
check("blackout: only while locked under the black cover, after its delay without real input",
      BlackoutRules.shouldBeDark(locked: true, blackCoverShown: true, delaySeconds: 5, secondsSinceInput: 5)
      && !BlackoutRules.shouldBeDark(locked: true, blackCoverShown: true, delaySeconds: 5, secondsSinceInput: 4.9)
      && !BlackoutRules.shouldBeDark(locked: false, blackCoverShown: true, delaySeconds: 5, secondsSinceInput: 60)
      && !BlackoutRules.shouldBeDark(locked: true, blackCoverShown: false, delaySeconds: 5, secondsSinceInput: 60)
      && !BlackoutRules.shouldBeDark(locked: true, blackCoverShown: true, delaySeconds: 0, secondsSinceInput: 600))
check("dimming: one saved brightness for lid and blackout (never the other's 0), back only when neither wants dark",
      DimRules.step(wantsDark: true, otherWantsDark: false, alreadyDark: false) == .saveAndDim
      && DimRules.step(wantsDark: true, otherWantsDark: true, alreadyDark: true) == .nothing
      && DimRules.step(wantsDark: true, otherWantsDark: false, alreadyDark: true) == .nothing
      && DimRules.step(wantsDark: true, otherWantsDark: true, alreadyDark: false) == .saveAndDim
      && DimRules.step(wantsDark: false, otherWantsDark: true, alreadyDark: true) == .nothing
      && DimRules.step(wantsDark: false, otherWantsDark: false, alreadyDark: true) == .restore
      && DimRules.step(wantsDark: false, otherWantsDark: false, alreadyDark: false) == .nothing)
do {
    var retry = SleepNowRetry()
    let start = Date(timeIntervalSince1970: 1_000_000)
    var real = 0
    // A failing "sleep now", asked every second for an hour.
    for second in 0..<3600 {
        let now = start.addingTimeInterval(TimeInterval(second))
        if second == 0 || retry.due(now: now) {
            real += 1
            retry.failed(now: now, retrySeconds: Config.lidRetrySeconds, maxTries: Config.lidSleepNowTries)
        }
    }
    var spaced = SleepNowRetry()
    spaced.failed(now: start, retrySeconds: Config.lidRetrySeconds, maxTries: Config.lidSleepNowTries)
    let early = spaced.due(now: start.addingTimeInterval(Config.lidRetrySeconds - 1))
    let onTime = spaced.due(now: start.addingTimeInterval(Config.lidRetrySeconds))
    spaced.reset()
    var deferred = SleepNowRetry()
    deferred.wait(until: start.addingTimeInterval(120))
    let deferredOK = deferred.pending && deferred.tries == 0 && !deferred.due(now: start.addingTimeInterval(119))
        && deferred.due(now: start.addingTimeInterval(120))
    check("lid: a failed sleep-now is retried lidRetrySeconds apart, a bounded number of times, and a new attempt starts fresh",
          Config.lidSleepNowTries >= 3 && Config.lidRetrySeconds >= 30
          && real == Config.lidSleepNowTries && !retry.pending
          && !early && onTime && !spaced.pending && spaced.tries == 0 && deferredOK)
}
check("dimming: once quitting starts nothing dims, but putting back still works",
      DimRules.step(wantsDark: true, otherWantsDark: false, alreadyDark: false, stopping: true) == .nothing
      && DimRules.step(wantsDark: false, otherWantsDark: false, alreadyDark: true, stopping: true) == .restore)
check("blackout: 5 s by default; a stored delay that isn't a choice falls back to it",
      Config.defaultBlackoutDelaySeconds == 5 && Config.blackoutDelayChoices.contains(Config.defaultBlackoutDelaySeconds)
      && Config.blackoutDelayChoices.contains(0)
      && BlackoutRules.delay(stored: nil) == Config.defaultBlackoutDelaySeconds
      && BlackoutRules.delay(stored: 7) == Config.defaultBlackoutDelaySeconds && BlackoutRules.delay(stored: 30) == 30
      && BlackoutRules.delay(stored: 0) == 0)
check("screen dark means brightness 0, for the lid and the blackout",
      Config.lidClosedBrightness == 0 && Config.blackoutBrightness == 0)
check("dialogs stay open a while, download packages are read, and the while-locked switch can turn on",
      Config.dialogTimeoutSeconds >= 60 && Config.keepAwakeDownloadMaxFiles > 0
      && Config.defaultLockedAwakeOnMode != .followMac)
check("risky switches start off, heat protection and the low-battery stop start on",
      LidSwitches.defaults == LidSwitches(stayAwakeOnCharger: false, stayAwakeOnBattery: false,
                                          slowDownWhenHot: true, sleepWhenHot: true)
      && !Config.defaultLidDimScreen && !Config.defaultCoverWhileLocked && !Config.defaultCoverBlack
      && !Config.defaultKeepAwakeAllowDisplaySleep && Config.defaultKeepAwakeStopOnLowBattery)
check("awake: low battery stops the while-locked keep-awake when no session runs",
      [LockedAwakeMode.displayOn, .macOnly].allSatisfy {
          KeepAwakeRules.level(locked: true, lockedMode: $0, sessionActive: false, allowDisplaySleep: false,
                               batteryLow: true) == .none
          && KeepAwakeRules.level(locked: true, lockedMode: $0, sessionActive: false, allowDisplaySleep: false,
                                  batteryLow: false) == $0.level
      })
check("awake: menu lengths fit the custom limit",
      (Config.keepAwakeMinuteChoices + Config.keepAwakeHourChoices.map { $0 * 60 })
        .allSatisfy { (1...Config.keepAwakeMaxMinutes).contains($0) })
var testCalendar = Calendar(identifier: .gregorian)
testCalendar.timeZone = TimeZone(identifier: "Asia/Kolkata")!
let noon = testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 12, minute: 0))!
check("awake: until a later time is today",
      KeepAwakeRules.nextTime(hour: 18, minute: 30, after: noon, calendar: testCalendar)
        == testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 18, minute: 30)))
check("awake: until an earlier time is tomorrow",
      KeepAwakeRules.nextTime(hour: 9, minute: 0, after: noon, calendar: testCalendar)
        == testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 9, minute: 0)))
check("awake: until a time means its first second",
      KeepAwakeRules.nextTime(hour: 18, minute: 30, after: noon.addingTimeInterval(45), calendar: testCalendar)
        == testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 22, hour: 18, minute: 30, second: 0)))
check("awake: a time within this very minute means tomorrow (it has already come)",
      KeepAwakeRules.nextTime(hour: 12, minute: 0, after: noon, calendar: testCalendar)
        == testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12, minute: 0))
      && KeepAwakeRules.nextTime(hour: 12, minute: 0, after: noon.addingTimeInterval(30), calendar: testCalendar)
        == testCalendar.date(from: DateComponents(year: 2026, month: 12, day: 23, hour: 12, minute: 0)))
do {
    let lengths = Config.keepAwakeMinuteChoices + Config.keepAwakeHourChoices.map { $0 * 60 }
    check("awake: every Minutes and Hours length is different (only one item is ticked)",
          Config.keepAwakeMinuteChoices.allSatisfy { $0 > 0 && $0 < 60 } && Set(lengths).count == lengths.count)
}
check("awake: odd times refused", KeepAwakeRules.nextTime(hour: 24, minute: 0, after: noon, calendar: testCalendar) == nil)
check("awake: download goes on while the file changes",
      KeepAwakeRules.downloadStillGoing(exists: true, lastChange: noon, now: noon.addingTimeInterval(60), quietSeconds: 120)
      && !KeepAwakeRules.downloadStillGoing(exists: true, lastChange: noon, now: noon.addingTimeInterval(120), quietSeconds: 120)
      && !KeepAwakeRules.downloadStillGoing(exists: false, lastChange: noon, now: noon, quietSeconds: 120))
var newYork = Calendar(identifier: .gregorian)
newYork.timeZone = TimeZone(identifier: "America/New_York")!
let springEve = newYork.date(from: DateComponents(year: 2026, month: 3, day: 7, hour: 23, minute: 0))!
check("awake: until a time that a clock change skips is the moment after the jump",
      KeepAwakeRules.nextTime(hour: 2, minute: 30, after: springEve, calendar: newYork)
        == newYork.date(from: DateComponents(year: 2026, month: 3, day: 8, hour: 3, minute: 0)))
let fallEve = newYork.date(from: DateComponents(year: 2026, month: 10, day: 31, hour: 23, minute: 0))!
check("awake: until a time a clock change repeats is the first one",
      KeepAwakeRules.nextTime(hour: 1, minute: 30, after: fallEve, calendar: newYork)
        == Date(timeIntervalSince1970: 1_793_511_000))   // 2026-11-01 01:30 -04:00
check("awake: low battery counts only with its switch on, and pauses the while-locked keep-awake",
      KeepAwakeRules.batteryLow(stopOn: true, battery: (true, 10), threshold: 20)
      && !KeepAwakeRules.batteryLow(stopOn: false, battery: (true, 10), threshold: 20)
      && !KeepAwakeRules.batteryLow(stopOn: true, battery: nil, threshold: 20)
      && KeepAwakeRules.lockedAwakePaused(mode: .displayOn, batteryLow: true)
      && KeepAwakeRules.lockedAwakePaused(mode: .macOnly, batteryLow: true)
      && !KeepAwakeRules.lockedAwakePaused(mode: .followMac, batteryLow: true)
      && !KeepAwakeRules.lockedAwakePaused(mode: .macOnly, batteryLow: false))
let nine = Date(timeIntervalSince1970: 1_000_000)
let clock: (Date) -> String = { $0 == nine ? "9:30 PM" : "other" }
check("awake: the menu's title names the running choice",
      AwakeText.menuTitle(choice: nil, session: nil, clock: clock) == "Keep Awake"
      && AwakeText.menuTitle(choice: .length(minutes: 30), session: nil, clock: clock) == "Keep Awake"
      && AwakeText.menuTitle(choice: .indefinitely, session: .until(KeepAwakeRules.untilTurnedOff), clock: clock)
        == "Keep Awake: Indefinitely"
      && AwakeText.menuTitle(choice: .length(minutes: 120), session: .until(nine), clock: clock) == "Keep Awake: For 2 h"
      && AwakeText.menuTitle(choice: .custom(minutes: 25), session: .until(nine), clock: clock) == "Keep Awake: For 25 min"
      && AwakeText.menuTitle(choice: .untilTime, session: .until(nine), clock: clock) == "Keep Awake: Until 9:30 PM"
      && AwakeText.menuTitle(choice: .whileApp, session: .whileAppRunning(bundleID: "a", name: "Safari"), clock: clock)
        == "Keep Awake: While Safari Runs"
      && AwakeText.menuTitle(choice: .whileDownloading, session: .whileDownloading(path: "/x/big.zip"), clock: clock)
        == "Keep Awake: While big.zip Downloads"
      && AwakeText.menuTitle(choice: .untilTime, session: .whileAppRunning(bundleID: "a", name: "Safari"), clock: clock)
        == "Keep Awake: On")
check("awake: the menu's line says what keeps the Mac awake and for how long",
      AwakeText.sessionLine(.until(nine), now: nine.addingTimeInterval(-2_820), clock: clock)
        == "Keeping awake · 47 min left (until 9:30 PM)"
      && AwakeText.sessionLine(.until(KeepAwakeRules.untilTurnedOff), now: nine, clock: clock)
        == "Keeping awake until you turn it off"
      && AwakeText.sessionLine(.whileAppRunning(bundleID: "a", name: "Safari"), now: nine, clock: clock)
        == "Keeping awake while Safari runs"
      && AwakeText.sessionLine(.whileDownloading(path: "/x/big.zip"), now: nine, clock: clock)
        == "Keeping awake while big.zip downloads")
do {
    let starts = AwakeStartChoice.all
    let menuOrder: [AwakeStartChoice] = [.indefinitely]
        + Config.keepAwakeMinuteChoices.map { .length(minutes: $0) }
        + Config.keepAwakeHourChoices.map { .length(minutes: $0 * 60) }
        + [.untilTime, .custom, .whileApp, .whileDownloading]
    check("Settings offers the Keep Awake menu's choices, in its order, each named once",
          starts == menuOrder && Set(starts.map(\.title)).count == starts.count
          && AwakeStartChoice.length(minutes: 120).title == "For \(AwakeText.length(minutes: 120))")
}
check("awake: lengths read in minutes, then hours", AwakeText.length(minutes: 45) == "45 min"
      && AwakeText.length(minutes: 60) == "1 h" && AwakeText.length(minutes: 150) == "2 h 30 min")
check("awake: time left reads in whole minutes, rounded up",
      AwakeText.timeLeft(0) == "1 min left" && AwakeText.timeLeft(59) == "1 min left"
      && AwakeText.timeLeft(2_820) == "47 min left" && AwakeText.timeLeft(2_821) == "48 min left"
      && AwakeText.timeLeft(3_600) == "1 h left" && AwakeText.timeLeft(7_500) == "2 h 5 min left")
check("awake: a session ends on time, when its app quits, when its download stops, or on low battery",
      KeepAwakeRules.endReason(.until(noon), now: noon, appRunning: true, downloadGoing: true, batteryLow: false) == .timeUp
      && KeepAwakeRules.endReason(.until(noon.addingTimeInterval(1)), now: noon, appRunning: true, downloadGoing: true, batteryLow: false) == nil
      && KeepAwakeRules.endReason(.whileAppRunning(bundleID: "a", name: "A"), now: noon, appRunning: false, downloadGoing: true, batteryLow: false) == .appQuit
      && KeepAwakeRules.endReason(.whileDownloading(path: "/x"), now: noon, appRunning: true, downloadGoing: false, batteryLow: false) == .downloadDone
      && KeepAwakeRules.endReason(.whileAppRunning(bundleID: "a", name: "A"), now: noon, appRunning: true, downloadGoing: false, batteryLow: false) == nil
      && KeepAwakeRules.endReason(.whileDownloading(path: "/x"), now: noon, appRunning: false, downloadGoing: true, batteryLow: false) == nil
      && KeepAwakeRules.endReason(.until(KeepAwakeRules.untilTurnedOff), now: noon, appRunning: true, downloadGoing: true, batteryLow: true) == .lowBattery)
var watch = DownloadWatch(now: noon)
let growing = watch.note(FileState(size: 10, modified: noon), now: noon.addingTimeInterval(100), quietSeconds: 120)
    && watch.note(FileState(size: 20, modified: noon), now: noon.addingTimeInterval(200), quietSeconds: 120)
let sameSizeNewDate = watch.note(FileState(size: 20, modified: noon.addingTimeInterval(300)),
                                 now: noon.addingTimeInterval(300), quietSeconds: 120)
let stalled = watch.note(FileState(size: 20, modified: noon.addingTimeInterval(300)), now: noon.addingTimeInterval(420), quietSeconds: 120)
var goneWatch = DownloadWatch(now: noon)
var dateWatch = DownloadWatch(now: noon)
_ = dateWatch.note(FileState(size: 20, modified: noon), now: noon, quietSeconds: 120)
let dateKeptItGoing = dateWatch.note(FileState(size: 20, modified: noon.addingTimeInterval(100)), now: noon.addingTimeInterval(100), quietSeconds: 120)
    && dateWatch.note(FileState(size: 20, modified: noon.addingTimeInterval(100)), now: noon.addingTimeInterval(210), quietSeconds: 120)
check("awake: a download watch follows size and date, stops when quiet or gone",
      growing && sameSizeNewDate && !stalled && dateKeptItGoing && !goneWatch.note(nil, now: noon, quietSeconds: 120))
check("awake: low battery ends every kind of session",
      KeepAwakeRules.endReason(.whileAppRunning(bundleID: "a", name: "A"), now: noon, appRunning: true, downloadGoing: true, batteryLow: true) == .lowBattery
      && KeepAwakeRules.endReason(.whileDownloading(path: "/x"), now: noon, appRunning: true, downloadGoing: true, batteryLow: true) == .lowBattery)
check("awake: the download is read more often than it may stay quiet",
      Config.keepAwakeDownloadCheckSeconds < Config.keepAwakeDownloadQuietSeconds)

// Lid closed and heat
let lidOn = LidSwitches(stayAwakeOnCharger: true, stayAwakeOnBattery: false, slowDownWhenHot: true, sleepWhenHot: true)
let lidBoth = LidSwitches(stayAwakeOnCharger: true, stayAwakeOnBattery: true)
check("lid: only while Lockjaw keeps the Mac awake",
      !LidRules.keepAwakeWithLidClosed(keepingAwake: false, onCharger: true, batteryLow: false, tooHot: false, switches: lidOn))
check("lid: on the charger with that switch on",
      LidRules.keepAwakeWithLidClosed(keepingAwake: true, onCharger: true, batteryLow: false, tooHot: false, switches: lidOn))
check("lid: on battery only with both switches, and never when low",
      !LidRules.keepAwakeWithLidClosed(keepingAwake: true, onCharger: false, batteryLow: false, tooHot: false, switches: lidOn)
      && LidRules.keepAwakeWithLidClosed(keepingAwake: true, onCharger: false, batteryLow: false, tooHot: false, switches: lidBoth)
      && !LidRules.keepAwakeWithLidClosed(keepingAwake: true, onCharger: false, batteryLow: true, tooHot: false, switches: lidBoth))
check("lid: \"also on battery\" alone does nothing (needs the charger switch)",
      !LidRules.keepAwakeWithLidClosed(keepingAwake: true, onCharger: false, batteryLow: false, tooHot: false,
                                       switches: LidSwitches(stayAwakeOnCharger: false, stayAwakeOnBattery: true))
      && !LidRules.keepAwakeWithLidClosed(keepingAwake: true, onCharger: true, batteryLow: false, tooHot: false,
                                          switches: LidSwitches(stayAwakeOnCharger: false, stayAwakeOnBattery: true)))
check("lid: never when too hot",
      !LidRules.keepAwakeWithLidClosed(keepingAwake: true, onCharger: true, batteryLow: false, tooHot: true, switches: lidOn))
let hotStart = Date(timeIntervalSince1970: 1_000_000)
/// Heat over time; every step with the lid shut by Lockjaw unless `shut` says otherwise.
func tracker(_ steps: [(HeatLevel, TimeInterval)], shut: Bool = true) -> HeatTracker {
    var heat = HeatTracker()
    for (level, at) in steps { heat.note(level, shut: shut, now: hotStart.addingTimeInterval(at), coolDownSeconds: 180) }
    return heat
}
let hotNow = tracker([(.serious, 0)])
check("heat: critical is always too hot (with sleep-when-hot on)",
      LidRules.tooHot(heat: .critical, tracker: HeatTracker(), now: hotStart, switches: lidOn, slowDownSeconds: 300, onBattery: true))
check("heat: serious waits for Low Power Mode to cool it first",
      !LidRules.tooHot(heat: .serious, tracker: hotNow, now: hotStart.addingTimeInterval(299), switches: lidOn, slowDownSeconds: 300, onBattery: true)
      && LidRules.tooHot(heat: .serious, tracker: hotNow, now: hotStart.addingTimeInterval(300), switches: lidOn, slowDownSeconds: 300, onBattery: true))
check("heat: serious without slow-down sleeps at once",
      LidRules.tooHot(heat: .serious, tracker: hotNow, now: hotStart,
                      switches: LidSwitches(stayAwakeOnCharger: true, slowDownWhenHot: false, sleepWhenHot: true), slowDownSeconds: 300, onBattery: true))
check("heat: risk accepted (sleep-when-hot off) never sleeps",
      !LidRules.tooHot(heat: .critical, tracker: hotNow, now: hotStart,
                       switches: LidSwitches(stayAwakeOnCharger: true, slowDownWhenHot: true, sleepWhenHot: false), slowDownSeconds: 300, onBattery: true))
check("heat on the charger: the same grace before a sleep, whatever the slow-down switch says",
      !LidRules.tooHot(heat: .serious, tracker: hotNow, now: hotStart.addingTimeInterval(299),
                       switches: LidSwitches(stayAwakeOnCharger: true, slowDownWhenHot: false), slowDownSeconds: 300, onBattery: false)
      && LidRules.tooHot(heat: .serious, tracker: hotNow, now: hotStart.addingTimeInterval(300),
                         switches: lidOn, slowDownSeconds: 300, onBattery: false))
check("heat on the charger with \"also on the charger\" off: keeps running when hot, but very hot still sleeps it",
      !LidRules.tooHot(heat: .serious, tracker: hotNow, now: hotStart.addingTimeInterval(3600),
                       switches: LidSwitches(stayAwakeOnCharger: true, sleepWhenHotOnCharger: false),
                       slowDownSeconds: 300, onBattery: false)
      && LidRules.tooHot(heat: .critical, tracker: hotNow, now: hotStart,
                         switches: LidSwitches(stayAwakeOnCharger: true, sleepWhenHotOnCharger: false),
                         slowDownSeconds: 300, onBattery: false)
      && LidRules.tooHot(heat: .serious, tracker: hotNow, now: hotStart.addingTimeInterval(300),
                         switches: LidSwitches(stayAwakeOnCharger: true, sleepWhenHotOnCharger: false),
                         slowDownSeconds: 300, onBattery: true)
      && LidRules.tooHot(heat: .serious, tracker: tracker([(.critical, 0), (.serious, 5)]), now: hotStart.addingTimeInterval(5),
                         switches: LidSwitches(stayAwakeOnCharger: true, sleepWhenHotOnCharger: false),
                         slowDownSeconds: 300, onBattery: false)
      && LidSwitches.defaults.sleepWhenHotOnCharger)
check("heat: normal and fair are fine", !LidRules.tooHot(heat: .fair, tracker: HeatTracker(), now: hotStart,
                                                          switches: lidOn, slowDownSeconds: 300, onBattery: true))
let flapping = tracker([(.serious, 0), (.fair, 60), (.serious, 90), (.fair, 150), (.serious, 200)])
check("heat: hot with the lid open is never too hot; the timer starts when it shuts",
      !LidRules.tooHot(heat: .serious, tracker: tracker([(.serious, 0)], shut: false), now: hotStart.addingTimeInterval(900),
                       switches: lidOn, slowDownSeconds: 300, onBattery: true)
      && {
          var heat = tracker([(.serious, 0)], shut: false)
          heat.note(.serious, shut: true, now: hotStart.addingTimeInterval(360), coolDownSeconds: 180)
          return !LidRules.tooHot(heat: .serious, tracker: heat, now: hotStart.addingTimeInterval(659), switches: lidOn, slowDownSeconds: 300, onBattery: true)
              && LidRules.tooHot(heat: .serious, tracker: heat, now: hotStart.addingTimeInterval(660), switches: lidOn, slowDownSeconds: 300, onBattery: true)
      }())
check("heat: cooling for a moment doesn't restart the sleep timer",
      flapping.hotSince == hotStart
      && LidRules.tooHot(heat: .serious, tracker: flapping, now: hotStart.addingTimeInterval(300), switches: lidOn, slowDownSeconds: 300, onBattery: true))
check("heat: still hot until cooled for the whole cool-down",
      tracker([(.serious, 0), (.fair, 10), (.normal, 189)]).isHot && !tracker([(.serious, 0), (.fair, 10), (.normal, 190)]).isHot)
let hotAgain = tracker([(.serious, 0), (.fair, 10), (.normal, 190), (.serious, 400)])
check("heat: once cooled down, a new hot spell starts a new sleep timer",
      hotAgain.shutHotSince == hotStart.addingTimeInterval(400)
      && !LidRules.tooHot(heat: .serious, tracker: hotAgain, now: hotStart.addingTimeInterval(699), switches: lidOn, slowDownSeconds: 300, onBattery: true)
      && LidRules.tooHot(heat: .serious, tracker: hotAgain, now: hotStart.addingTimeInterval(700), switches: lidOn, slowDownSeconds: 300, onBattery: true))
check("heat: hot again in the middle of a cool-down starts the cool-down over",
      tracker([(.serious, 0), (.fair, 10), (.serious, 100), (.fair, 195)]).isHot)
check("heat: after a heat sleep, lid mode waits for the cool-down",
      LidRules.tooHot(heat: .fair, tracker: tracker([(.serious, 0), (.fair, 400)]), now: hotStart.addingTimeInterval(400),
                      switches: lidOn, slowDownSeconds: 300, onBattery: true))
check("lid: each closed-lid state has its own menu text (none when lid mode isn't in use)",
      ClosedLidStatus.notInUse.menuText == nil
      && ClosedLidStatus.staysAwake.menuText == "Lid closed: Mac stays awake"
      && [ClosedLidStatus.sleepsRuleMissing, .sleepsTooHot, .sleepsOnBattery, .sleepsBatteryLow, .sleepsNotSwitchedYet]
        .allSatisfy { $0.menuText?.hasPrefix("Lid closed: Mac sleeps (") == true }
      && Set([ClosedLidStatus.sleepsRuleMissing, .sleepsTooHot, .sleepsOnBattery, .sleepsBatteryLow,
              .sleepsNotSwitchedYet].compactMap(\.menuText)).count == 5
      && LidRules.closedLidStatus(hasLid: true, keepingAwake: true, ruleInstalled: true, onCharger: false, batteryLow: true,
                                  tooHot: false, switches: LidSwitches(stayAwakeOnCharger: true), sleepIsOff: false,
                                  docked: false) == .sleepsOnBattery)
check("lid: the menu's closed-lid line says what macOS really has, then why it would sleep",
      { () -> Bool in
          let flags = [false, true]
          for keepingAwake in flags { for rule in flags { for charger in flags { for low in flags { for hot in flags {
              for onCharger in flags { for onBattery in flags { for sleepOff in flags { for docked in flags {
                  let switches = LidSwitches(stayAwakeOnCharger: onCharger, stayAwakeOnBattery: onBattery)
                  let status = LidRules.closedLidStatus(hasLid: true, keepingAwake: keepingAwake, ruleInstalled: rule,
                                                        onCharger: charger, batteryLow: low, tooHot: hot,
                                                        switches: switches, sleepIsOff: sleepOff, docked: docked)
                  let wanted = rule && LidRules.keepAwakeWithLidClosed(keepingAwake: keepingAwake, onCharger: charger,
                                                                       batteryLow: low, tooHot: hot, switches: switches)
                  if !keepingAwake { if status != .notInUse { return false }; continue }
                  if sleepOff || docked { if status != .staysAwake { return false }; continue }
                  if !onCharger { if status != .notInUse { return false }; continue }
                  if status == .staysAwake || status == .notInUse { return false }
                  if (status == .sleepsNotSwitchedYet) != wanted { return false }
              } } } }
          } } } } }
          return true
      }()
      && LidRules.closedLidStatus(hasLid: false, keepingAwake: true, ruleInstalled: true, onCharger: true, batteryLow: false,
                                  tooHot: false, switches: LidSwitches(stayAwakeOnCharger: true), sleepIsOff: true,
                                  docked: false) == .notInUse
      && LidRules.closedLidStatus(hasLid: true, keepingAwake: true, ruleInstalled: true, onCharger: false, batteryLow: false,
                                  tooHot: false, switches: LidSwitches(stayAwakeOnCharger: true), sleepIsOff: false,
                                  docked: false) == .sleepsOnBattery
      && LidRules.closedLidStatus(hasLid: true, keepingAwake: true, ruleInstalled: false, onCharger: true, batteryLow: false,
                                  tooHot: true, switches: LidSwitches(stayAwakeOnCharger: true), sleepIsOff: false,
                                  docked: false) == .sleepsRuleMissing
      && LidRules.closedLidStatus(hasLid: true, keepingAwake: true, ruleInstalled: true, onCharger: true, batteryLow: true,
                                  tooHot: true, switches: LidSwitches(stayAwakeOnCharger: true), sleepIsOff: false,
                                  docked: false) == .sleepsTooHot
      && LidRules.closedLidStatus(hasLid: true, keepingAwake: true, ruleInstalled: true, onCharger: false, batteryLow: true,
                                  tooHot: false,
                                  switches: LidSwitches(stayAwakeOnCharger: true, stayAwakeOnBattery: true),
                                  sleepIsOff: false, docked: false) == .sleepsBatteryLow)
check("heat: Low Power Mode only on battery, while shut by Lockjaw, hot, with the switch",
      LidRules.wantsLowPower(keepingAwakeShut: true, onBattery: true, tracker: hotNow, switches: lidOn)
      && !LidRules.wantsLowPower(keepingAwakeShut: false, onBattery: true, tracker: hotNow, switches: lidOn)
      && !LidRules.wantsLowPower(keepingAwakeShut: true, onBattery: true, tracker: HeatTracker(), switches: lidOn)
      && !LidRules.wantsLowPower(keepingAwakeShut: true, onBattery: true, tracker: hotNow,
                                 switches: LidSwitches(stayAwakeOnCharger: true, slowDownWhenHot: false)))
check("heat: never slows the Mac on the charger, even shut and hot",
      !LidRules.wantsLowPower(keepingAwakeShut: true, onBattery: false, tracker: hotNow, switches: lidOn))
check("lid: docked only on power with an external display",
      LidRules.isDocked(onCharger: true, externalDisplay: true) && !LidRules.isDocked(onCharger: false, externalDisplay: true)
      && !LidRules.isDocked(onCharger: true, externalDisplay: false))
check("lid: sleep now only when macOS itself would sleep a shut Mac",
      LidRules.shouldSleepNow(lidClosed: true, lidCausesSleep: true, sleepStillOff: false)
      && !LidRules.shouldSleepNow(lidClosed: true, lidCausesSleep: false, sleepStillOff: false)   // docked
      && !LidRules.shouldSleepNow(lidClosed: false, lidCausesSleep: true, sleepStillOff: false)
      && !LidRules.shouldSleepNow(lidClosed: true, lidCausesSleep: true, sleepStillOff: true))   // another app
check("lid: the system rule is exactly these commands, for the account's number",
      LidRules.sudoersLines(user: "alex", uid: 501)?.last == "#501 ALL=(root) NOPASSWD: "
        + "/usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1, "
        + "/usr/bin/pmset -c lowpowermode 0, /usr/bin/pmset -c lowpowermode 1, "
        + "/usr/bin/pmset -b lowpowermode 0, /usr/bin/pmset -b lowpowermode 1, /usr/bin/pmset sleepnow"
      && LidRules.sudoersLines(user: "alex", uid: 501)?.count == 2
      && LidRules.sudoersLines(user: "ADMIN", uid: 502)?.last?.hasPrefix("#502 ") == true
      && LidRules.sudoersLines(user: "alex", uid: 0) == nil)
check("lid: what Lockjaw runs is what the rule allows",
      PmsetCommand.all.allSatisfy { $0.sudoArguments == ["-n"] + $0.sudoersLine.split(separator: " ").map(String.init) })
check("lid: ordinary user names are accepted", ["alex", "_x", "a.b-c_1"].allSatisfy { LidRules.sudoersLines(user: $0, uid: 501) != nil })
check("lid: odd user names are refused",
      ["a b", "x ALL=(ALL) ALL", "", "ALL", "all", "1abc", "-x", ".x", "a'b", "a\nb", String(repeating: "a", count: 65), "jörg", "émile"]
        .allSatisfy { LidRules.sudoersLines(user: $0, uid: 501) == nil }
      && LidRules.sudoersLines(user: String(repeating: "a", count: 64), uid: 501) != nil)
check("lid: one rule file per account, named by its number",
      LidRules.sudoersFile(uid: 501) == "/etc/sudoers.d/lockjaw-501" && LidRules.sudoersFile(uid: 0) == nil)
let installLine = LidRules.installCommand(user: "alex", uid: 501) ?? ""
let ruleText = (LidRules.sudoersLines(user: "alex", uid: 501) ?? []).map { "'\($0)'" }.joined(separator: " ")
check("lid: the rule is written, checked (and only then installed) by root in one go",
      installLine == "umask 077; t=$(/usr/bin/mktemp /private/tmp/lockjaw.XXXXXX) || exit 1; "
        + "/usr/bin/printf '%s\\n' \(ruleText) > \"$t\" && /usr/sbin/visudo -cf \"$t\" "
        + "&& /usr/bin/install -S -m 0440 -o root -g wheel \"$t\" '/etc/sudoers.d/lockjaw-501' && /bin/rm -f '\(Config.legacySudoersFile)'; "
        + "s=$?; /bin/rm -f \"$t\"; exit $s")
let ruleCheckFile = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-rule-check-\(UUID().uuidString)")
try? ((LidRules.sudoersLines(user: "alex", uid: 501) ?? []).joined(separator: "\n") + "\n")
    .write(to: ruleCheckFile, atomically: true, encoding: .utf8)
check("lid: visudo accepts the rule", runTool("/usr/sbin/visudo", ["-cf", ruleCheckFile.path]) == 0)
try? FileManager.default.removeItem(at: ruleCheckFile)
check("lid: removing the rule can undo Lockjaw's changes in the same step",
      LidRules.removeCommand(uid: 501) == "/bin/rm -f '/etc/sudoers.d/lockjaw-501' '\(Config.legacySudoersFile)'"
      && LidRules.removeCommand(uid: 501, undoFirst: [.disableSleep(false)])
        == "/usr/bin/pmset -a disablesleep 0 && /bin/rm -f '/etc/sudoers.d/lockjaw-501' '\(Config.legacySudoersFile)'"
      && LidRules.removeCommand(uid: 0) == nil)
/// Reads an AppleScript string literal back, the way AppleScript does (\\ and \" only).
func appleScriptString(_ script: String, after marker: String) -> String? {
    guard let start = script.range(of: marker + "\"") else { return nil }
    var out = "", escaping = false
    for character in script[start.upperBound...] {
        if escaping { out.append(character); escaping = false; continue }
        if character == "\\" { escaping = true; continue }
        if character == "\"" { return out }
        out.append(character)
    }
    return nil
}
let adminScript = LidRules.adminScript(command: installLine, prompt: "Say \"yes\" \\ ok")
check("lid: the root shell gets exactly the install command (AppleScript quoting)",
      appleScriptString(adminScript, after: "do shell script ") == installLine
      && appleScriptString(adminScript, after: "with prompt ") == "Say \"yes\" \\ ok"
      && adminScript.hasSuffix(" with administrator privileges"))
check("lid: Lockjaw only switches back its own change",
      LidRules.sleepAction(wanted: true, ours: false, sleepIsOff: false) == .turnOff
      && LidRules.sleepAction(wanted: true, ours: false, sleepIsOff: true) == .none        // another app has it off
      && LidRules.sleepAction(wanted: false, ours: false, sleepIsOff: true) == .none       // never undo another app's
      && LidRules.sleepAction(wanted: false, ours: true, sleepIsOff: true) == .turnBackOn
      && LidRules.sleepAction(wanted: true, ours: true, sleepIsOff: false) == .forget      // someone turned it back on
      && LidRules.sleepAction(wanted: true, ours: true, sleepIsOff: true) == .none
      && LidRules.sleepAction(wanted: false, ours: true, sleepIsOff: false) == .forget    // already back on
      && LidRules.sleepAction(wanted: false, ours: false, sleepIsOff: false) == .none)
check("lid: while a stopped command may still land, nothing is turned on, off or forgotten",
      [false, true].allSatisfy { wanted in [false, true].allSatisfy { ours in [false, true].allSatisfy { off in
          LidRules.sleepAction(wanted: wanted, ours: ours, sleepIsOff: off, commandRunning: true) == .none } } })
check("lid: a kill signal gives putting lid settings back its whole worst-case time",
      Config.quitSignalGraceSeconds > Config.lidRestoreWorstSeconds)
check("heat: once critical, too hot until cooled down",
      LidRules.tooHot(heat: .serious, tracker: tracker([(.critical, 0), (.serious, 5)]), now: hotStart.addingTimeInterval(5),
                      switches: lidOn, slowDownSeconds: 300, onBattery: true)
      && !LidRules.tooHot(heat: .fair, tracker: tracker([(.critical, 0), (.fair, 10), (.normal, 200)]),
                          now: hotStart.addingTimeInterval(200), switches: lidOn, slowDownSeconds: 300, onBattery: true))

// Menu bar icon motion (B2)
let iconBase = IconLook(screenLit: false, keyboardDark: 0, lock: nil, mark: .none)
check("animations: today's look by default, and an unknown stored name falls back to it",
      LockAnimationStyle.stored(nil) == .glassRings && LockAnimationStyle.stored("spiral") == .glassRings
      && LockAnimationStyle.stored("iris") == .iris && IconAnimationStyle.stored(nil) == .lockDrop
      && IconAnimationStyle.stored("none") == IconAnimationStyle.none
      && Set(LockAnimationStyle.allCases.map(\.title)).count == LockAnimationStyle.allCases.count
      && Set(IconAnimationStyle.allCases.map(\.title)).count == IconAnimationStyle.allCases.count)
check("saved animation names stay the same (a rename would reset everyone's pick)",
      LockAnimationStyle.allCases.map(\.rawValue) == ["glassRings", "iris", "curtain", "pulse", "fade", "none"]
      && IconAnimationStyle.allCases.map(\.rawValue) == ["lockDrop", "fade", "none"])
check("Pulse timings are shares of its run (the ring always plays)",
      Config.pulseRingStartShare >= 0 && Config.pulseRingStartShare < 1
      && Config.pulseGlowShare > 0 && Config.pulseGlowShare <= 1 && Config.simpleAnimationSeconds > 0)
do {
    let readmeText = (try? String(contentsOfFile: "README.md", encoding: .utf8)) ?? ""
    check("the README gives the cover text's default and limit as the app has them",
          readmeText.contains("| Text on the cover | \(Config.coverText) |")
          && readmeText.contains("up to \(Config.coverTextMaxLength) characters"))
}
check("icon fade: the lock fades in with the keyboard on lock, and is gone after unlocking",
      IconMotion.fading(iconBase, t: 0, locking: true).lock == nil
      && IconMotion.fading(iconBase, t: 0.5, locking: true).lock?.alpha == 0.5
      && IconMotion.fading(iconBase, t: 0.5, locking: true).keyboardDark == 0.5
      && IconMotion.fading(iconBase, t: 1, locking: true).keyboardDark == 1
      && IconMotion.fading(iconBase, t: 0.25, locking: false).lock?.alpha == 0.75
      && IconMotion.fading(iconBase, t: 1, locking: false).lock == nil
      && IconMotion.fading(iconBase, t: 1, locking: false).keyboardDark == 0)
do {
    var fader = IconAnimator()
    fader.start(locking: true, style: .fade)
    var frame = iconBase
    for _ in 0..<200 where fader.running { frame = fader.step(0.05, base: iconBase) }
    check("icon fade: the animator plays the chosen style to the end", !fader.running
          && fader.style == .fade && frame.lock?.alpha == 1 && frame.lock?.offsetY == 0)
    var midFade = IconAnimator()
    midFade.start(locking: true, style: .fade)
    let early = midFade.step(Config.menuIconLockSeconds / 4, base: iconBase)
    check("icon fade: part-way it fades where it rests (it doesn't fall like Lock drop)",
          early.lock?.offsetY == 0 && abs((early.lock?.alpha ?? 0) - 0.25) < 0.01)
    var unfade = IconAnimator()
    unfade.start(locking: false, style: .fade)
    let midUnfade = unfade.step(Config.menuIconUnlockSeconds / 4, base: iconBase)
    check("icon fade: unlocking fades out where it rests (it doesn't lift away like Lock drop)",
          midUnfade.lock?.offsetY == 0 && midUnfade.lock?.shackleOpen == 0
          && abs((midUnfade.lock?.alpha ?? 0) - 0.75) < 0.01)
    var turned = IconAnimator()
    turned.start(locking: true, style: .lockDrop)
    _ = turned.step(Config.menuIconLockSeconds / 4, base: iconBase)
    turned.start(locking: false, style: .fade)
    check("icon: a motion turned around keeps the style it started with (no jump)",
          turned.style == .lockDrop && turned.direction == -1 && turned.running)
}
check("cover text: one line, trimmed, at most the limit; empty means no words; none stored means the default",
      CoverText.cleaned("  Back\nsoon  ") == "Back soon"
      && CoverText.cleaned(String(repeating: "a", count: 99)).count == Config.coverTextMaxLength
      && CoverText.shown("") == nil && CoverText.shown("   ") == nil
      && CoverText.shown(nil) == Config.coverText && CoverText.shown("Hi") == "Hi"
      && CoverText.typing("a\r\nb") == "a b" && CoverText.typing("Hi ") == "Hi "
      && CoverText.cleaned("   " + String(repeating: "a", count: 60)).count == Config.coverTextMaxLength
      && CoverText.typing(String(repeating: "a", count: 99)).count == Config.coverTextMaxLength
      && CoverText.cleaned(String(repeating: "a", count: 59) + " b") == CoverText.cleaned(CoverText.cleaned(String(repeating: "a", count: 59) + " b"))
      && Config.coverText.count <= Config.coverTextMaxLength)
check("icon: the lock starts above the screen, open", (IconMotion.locking(iconBase, t: 0).lock?.offsetY ?? 0) <= -Config.menuIconDropHeight + 0.001
      && IconMotion.locking(iconBase, t: 0).lock?.shackleOpen == 1 && IconMotion.locking(iconBase, t: 0).keyboardDark == 0)
check("icon: locking ends shut, resting, keyboard dark",
      IconMotion.locking(iconBase, t: 1).lock == LockPose() && IconMotion.locking(iconBase, t: 1).keyboardDark == 1)
check("icon: it squashes on landing", (IconMotion.locking(iconBase, t: 0.56).lock?.scaleX ?? 1) > 1.1
      && (IconMotion.locking(iconBase, t: 0.56).lock?.scaleY ?? 1) < 0.9)
check("icon: unlocking ends with no lock and a light keyboard",
      IconMotion.unlocking(iconBase, t: 1).lock == nil && IconMotion.unlocking(iconBase, t: 1).keyboardDark == 0)
check("icon: unlocking opens the shackle first", IconMotion.unlocking(iconBase, t: 0.3).lock?.shackleOpen == 1
      && IconMotion.unlocking(iconBase, t: 0.3).lock?.offsetY == 0)
check("icon: a lit screen stays lit through the animation",
      IconMotion.locking(IconLook(screenLit: true), t: 0.5).screenLit && IconMotion.unlocking(IconLook(screenLit: true), t: 0.5).screenLit)
check("icon: animation progress outside 0…1 is held at the ends",
      IconMotion.locking(iconBase, t: 1.4) == IconMotion.locking(iconBase, t: 1)
      && IconMotion.locking(iconBase, t: -1) == IconMotion.locking(iconBase, t: 0)
      && IconMotion.unlocking(iconBase, t: 1.4) == IconMotion.unlocking(iconBase, t: 1))
check("icon: locking ends where unlocking starts", IconMotion.locking(iconBase, t: 1) == IconMotion.unlocking(iconBase, t: 0))
check("icon: the lock only falls downwards",
      stride(from: 0.0, to: 0.5, by: 0.05).allSatisfy {
          (IconMotion.locking(iconBase, t: $0).lock?.offsetY ?? 0) <= (IconMotion.locking(iconBase, t: $0 + 0.05).lock?.offsetY ?? 0)
      })
func play(_ steps: [(Bool?, TimeInterval)], style: IconAnimationStyle = .lockDrop)
    -> (frames: [IconLook], animator: IconAnimator) {
    var animator = IconAnimator()
    var frames: [IconLook] = []
    for (start, seconds) in steps {
        if let start { animator.start(locking: start, style: style) }
        var left = seconds
        while left > 0, animator.running {
            frames.append(animator.step(1 / 30, base: IconLook()))
            left -= 1 / 30
        }
    }
    return (frames, animator)
}
/// The biggest change between two frames (each part 0…1). The shackle's click and the lock's
/// first appearance take a couple of frames on purpose, so up to 0.5 is a quick move, not a
/// jump. A lock that's gone counts as the same pose, invisible.
func biggestStep(_ frames: [IconLook]) -> Double {
    zip(frames, frames.dropFirst()).map { a, b in
        var pa = a.lock ?? b.lock ?? LockPose(), pb = b.lock ?? a.lock ?? LockPose()
        if a.lock == nil { pa.alpha = 0 }
        if b.lock == nil { pb.alpha = 0 }
        return [abs(pa.offsetY - pb.offsetY) / Config.menuIconDropHeight, abs(pa.alpha - pb.alpha),
                abs(pa.shackleOpen - pb.shackleOpen), abs(a.keyboardDark - b.keyboardDark)].max() ?? 0
    }.max() ?? 0
}
let lockThenUnlock = play([(true, 0.3), (false, 5)])
check("icon: unlocking mid-lock runs the lock back out, invisibly at the end",
      !lockThenUnlock.animator.running && lockThenUnlock.animator.progress == 0
      && lockThenUnlock.frames.last?.lock?.alpha == 0 && biggestStep(lockThenUnlock.frames) <= 0.5)
let midUnlock = play([(true, 5), (false, 0.2), (true, 5)])
check("icon: locking mid-unlock brings the lock back to rest",
      midUnlock.frames.last == IconMotion.unlocking(IconLook(), t: 0)
      && midUnlock.frames.last?.keyboardDark == 1 && biggestStep(midUnlock.frames) <= 0.5 && !midUnlock.animator.running)
let doubleFlip = play([(true, 0.2), (false, 0.05), (true, 5)])
check("icon: turned around twice, it runs forwards again to the end",
      doubleFlip.frames.last == IconMotion.locking(IconLook(), t: 1) && biggestStep(doubleFlip.frames) <= 0.5)
check("icon: the lit screen stays lit through every motion, also after a reverse",
      { () -> Bool in
          var animator = IconAnimator()
          var allLit = true
          for (start, steps) in [(true, 5), (false, 3), (true, 30)] {
              animator.start(locking: start)
              for _ in 0..<steps { allLit = allLit && animator.step(1 / 30, base: IconLook(screenLit: true)).screenLit }
          }
          return allLit
      }())
check("icon: a reverse runs back at the same speed",
      { () -> Bool in
          var animator = IconAnimator()
          animator.start(locking: true)
          _ = animator.step(0.3, base: IconLook())
          animator.start(locking: false)
          _ = animator.step(0.3 - 1 / 60, base: IconLook())
          return animator.running && animator.progress <= 1 / 30 + 0.0001
      }())
check("icon: each motion takes its own time",
      abs(play([(true, 5)]).frames.count - Int((Config.menuIconLockSeconds * 30).rounded(.up))) <= 1
      && abs(play([(false, 5)]).frames.count - Int((Config.menuIconUnlockSeconds * 30).rounded(.up))) <= 1)
check("icon: a warning or pause mark never shows during a motion (the lock is drawn)",
      { () -> Bool in
          var animator = IconAnimator()
          animator.start(locking: true)
          var frames: [IconLook] = []
          while animator.running { frames.append(animator.step(1 / 30, base: IconLook(mark: .warning))) }
          return frames.allSatisfy { $0.mark == .none }
      }())
check("icon: both motions move smoothly (no jumps between frames)",
      biggestStep(play([(true, 5)]).frames) <= 0.5 && biggestStep(play([(false, 5)]).frames) <= 0.5)
check("icon fade: ends exactly on the resting locked look, moves smoothly both ways, and turns around cleanly",
      play([(true, 5)], style: .fade).frames.last == IconMotion.locking(IconLook(), t: 1)
      && biggestStep(play([(true, 5)], style: .fade).frames) <= 0.5
      && biggestStep(play([(false, 5)], style: .fade).frames) <= 0.5
      && play([(true, 0.3), (false, 5)], style: .fade).frames.last?.lock == nil
      && biggestStep(play([(true, 0.3), (false, 5)], style: .fade).frames) <= 0.5
      && play([(true, 5), (false, 0.2), (true, 5)], style: .fade).frames.last == IconMotion.locking(IconLook(), t: 1))
check("icon: unlocked is the plain outline",
      IconLook.current(locked: false, secureTyping: false, paused: false, autoLock: true, keepingAwake: false) == IconLook()
      && IconLook.current(locked: false, secureTyping: true, paused: false, autoLock: true, keepingAwake: false) == IconLook())
check("icon: kept awake lights the screen",
      IconLook.current(locked: false, secureTyping: false, paused: false, autoLock: true, keepingAwake: true).screenLit)
check("icon: paused shows pause bars only with auto-lock on",
      IconLook.current(locked: false, secureTyping: false, paused: true, autoLock: true, keepingAwake: false).mark == .pause
      && IconLook.current(locked: false, secureTyping: false, paused: true, autoLock: false, keepingAwake: false).mark == .none)
check("icon: locked = lock on the screen, keyboard dark",
      IconLook.current(locked: true, secureTyping: false, paused: true, autoLock: true, keepingAwake: false)
        == IconLook(screenLit: false, keyboardDark: 1, lock: LockPose(), mark: .none))
check("icon: secure typing shows the warning instead of the lock",
      IconLook.current(locked: true, secureTyping: true, paused: false, autoLock: true, keepingAwake: false)
        == IconLook(screenLit: false, keyboardDark: 1, lock: nil, mark: .warning))
check("icon: VoiceOver hears every state",
      IconLook.current(locked: true, secureTyping: false, paused: false, autoLock: true, keepingAwake: true).spokenState
        == "locked, keeping this Mac awake"
      && IconLook.current(locked: false, secureTyping: false, paused: true, autoLock: true, keepingAwake: false).spokenState
        == "unlocked, auto-lock paused"
      && IconLook.current(locked: true, secureTyping: true, paused: false, autoLock: true, keepingAwake: false).spokenState
        == "locked, secure typing is on, so keys may get through")
check("icon: the lock appears as it starts to fall (so a reverse ends with it gone)",
      IconMotion.locking(iconBase, t: 0).lock?.alpha == 0 && IconMotion.locking(iconBase, t: 0.2).lock?.alpha == 1)

// Check for Updates
check("version: newer patch", UpdateRules.isNewer("v1.0.4", than: "1.0.3"))
check("version: same is not newer", !UpdateRules.isNewer("v1.0.3", than: "1.0.3"))
check("version: older is not newer", !UpdateRules.isNewer("1.0.2", than: "1.0.3"))
check("version: 1.0.10 beats 1.0.9 (numbers, not text)", UpdateRules.isNewer("1.0.10", than: "1.0.9"))
check("version: missing parts count as 0", !UpdateRules.isNewer("1.1", than: "1.1.0")
      && UpdateRules.isNewer("1.1.1", than: "1.1"))
check("version: odd tags are never newer", !UpdateRules.isNewer("v2.0-beta", than: "1.0.3")
      && !UpdateRules.isNewer("", than: "1.0.3") && !UpdateRules.isNewer("1..2", than: "1.0.3"))
check("version: tag without v", UpdateRules.plainVersion("v1.0.3") == "1.0.3"
      && UpdateRules.plainVersion("1.0.3") == "1.0.3")
let sampleHex = String(repeating: "ab", count: 32)
check("digest: GitHub's sha256 form is read", UpdateRules.sha256Hex(fromDigest: "sha256:\(sampleHex.uppercased())") == sampleHex)
check("digest: wrong kind, length or letters refused",
      UpdateRules.sha256Hex(fromDigest: "md5:\(sampleHex)") == nil
      && UpdateRules.sha256Hex(fromDigest: "sha256:abc") == nil
      && UpdateRules.sha256Hex(fromDigest: "sha256:" + String(repeating: "zz", count: 32)) == nil
      && UpdateRules.sha256Hex(fromDigest: nil) == nil)

func sampleRelease(tag: String = "v1.0.4", zip: String = Config.releaseZipName,
                   url: String? = nil, digest: String? = "sha256:\(String(repeating: "ab", count: 32))") -> LatestRelease? {
    let link = url ?? "\(Config.releaseDownloadPrefix)\(tag)/\(zip)"
    var asset: [String: Any] = ["name": zip, "browser_download_url": link]
    if let digest { asset["digest"] = digest }
    let json: [String: Any] = ["tag_name": tag, "assets": [asset]]
    guard let data = try? JSONSerialization.data(withJSONObject: json) else { return nil }
    return try? JSONDecoder().decode(LatestRelease.self, from: data)
}
func sampleOffer(_ release: LatestRelease?) -> ReleaseOffer? {
    release.flatMap { UpdateRules.offer(from: $0, zipName: Config.releaseZipName,
                                        downloadPrefix: Config.releaseDownloadPrefix) }
}
check("release: GitHub's answer is read into an offer", sampleOffer(sampleRelease())?.version == "1.0.4"
      && sampleOffer(sampleRelease())?.sha256 == sampleHex)
check("release: no offer without GitHub's checksum", sampleOffer(sampleRelease(digest: nil)) == nil)
check("release: no offer from another site, even with the same path",
      sampleOffer(sampleRelease(url: "https://example.com/\(Config.releaseZipName)")) == nil
      && sampleOffer(sampleRelease(url: Config.releaseDownloadPrefix.replacingOccurrences(of: "github.com", with: "evil.example")
                                      + "v1.0.4/\(Config.releaseZipName)")) == nil)
check("release: no offer without the app's zip", sampleOffer(sampleRelease(zip: "Other.zip")) == nil)
check("release: no offer for an odd tag", sampleOffer(sampleRelease(tag: "nightly")) == nil)
check("release: no offer from a link that climbs out of the releases",
      sampleOffer(sampleRelease(url: "\(Config.releaseDownloadPrefix)../../../other/repo/\(Config.releaseZipName)")) == nil
      && sampleOffer(sampleRelease(url: Config.releaseDownloadPrefix.replacingOccurrences(of: "https:", with: "http:") + "v1.0.4/x.zip")) == nil)
check("release: no offer from another owner's or repository's releases on GitHub",
      sampleOffer(sampleRelease(url: "https://github.com/evil/repo/releases/download/v1.0.4/\(Config.releaseZipName)")) == nil
      && sampleOffer(sampleRelease(url: "https://github.com/Rsng-Phoenix/lockjaw-evil/releases/download/v1.0.4/\(Config.releaseZipName)")) == nil)
check("update: a download follows redirects only to GitHub's own hosts, over https",
      ["https://github.com/x", "https://release-assets.githubusercontent.com/x", "https://objects.githubusercontent.com/x"]
        .allSatisfy { UpdateRules.isAllowedRedirect(URL(string: $0)) }
      && !["https://evilgithub.com/x", "https://github.com.evil.com/x", "http://github.com/x", "https://example.com/x"]
        .contains { UpdateRules.isAllowedRedirect(URL(string: $0)) }
      && !UpdateRules.isAllowedRedirect(nil) && !UpdateRules.isAllowedRedirect(URL(string: "https://github.com:8443/x")))
check("release: no offer from a link with a port, a user name or a query",
      ["https://github.com:8443/Rsng-Phoenix/lockjaw/releases/download/v1.0.4/\(Config.releaseZipName)",
       "https://x@github.com/Rsng-Phoenix/lockjaw/releases/download/v1.0.4/\(Config.releaseZipName)",
       "\(Config.releaseDownloadPrefix)v1.0.4/\(Config.releaseZipName)?x=1"].allSatisfy { sampleOffer(sampleRelease(url: $0)) == nil })
check("release: a link with a lone \".\" part is refused, a capitalised host is the same host",
      sampleOffer(sampleRelease(url: "\(Config.releaseDownloadPrefix)./v1.0.4/\(Config.releaseZipName)")) == nil
      && sampleOffer(sampleRelease(url: Config.releaseDownloadPrefix.replacingOccurrences(of: "github.com", with: "GitHub.com")
                                      + "v1.0.4/\(Config.releaseZipName)")) != nil)
check("version: a part longer than 9 digits is refused", UpdateRules.versionParts("1.0.1234567890") == nil
      && UpdateRules.versionParts("1.0.123456789") == [1, 0, 123_456_789])
check("update: a download is kept only after its checksum, unzipping and app check pass, in that order",
      { () -> Bool in
          var steps: [String] = []
          let check: (String?, Bool, Bool, Bool) -> DownloadCheck = { sha, unzips, isApp, runs in
              UpdateRules.checkDownload(sha: sha, expectedSHA: "aa", unzip: { steps.append("unzip"); return unzips },
                                        isExpectedApp: { steps.append("app"); return isApp },
                                        runsHere: { steps.append("runs"); return runs })
          }
          let unreadable = check(nil, true, true, true), wrongSum = check("bb", true, true, true)
          let quiet = steps.isEmpty
          let noUnzip = check("aa", false, true, true) == .unzipFailed && steps == ["unzip"]
          steps = []
          let notApp = check("aa", true, false, true) == .wrongApp && steps == ["unzip", "app"]
          steps = []
          let notHere = check("aa", true, true, false) == .cannotRunHere && steps == ["unzip", "app", "runs"]
          return unreadable == .unreadable && wrongSum == .wrongChecksum && quiet && noUnzip && notApp && notHere
              && check("aa", true, true, true) == .passed
      }())
check("version: a tag's outer spaces don't matter", UpdateRules.versionParts(" v1.0.4 ") == [1, 0, 4]
      && UpdateRules.plainVersion(" v1.0.4 ") == "1.0.4")
check("version: digits only (no + or spaces inside)", UpdateRules.versionParts("+1.0.4") == nil
      && UpdateRules.versionParts("1.0.+4") == nil && UpdateRules.versionParts("1. 0") == nil)
check("update: the signature check is complete and strict",
      UpdateRules.codesignCheckFlags == ["--verify", "--deep", "--strict"])
check("update: only Lockjaw's own plist at the expected version passes",
      UpdateRules.isExpectedInfo(bundleID: Config.bundleID, version: "1.0.4", expectedVersion: "1.0.4")
      && !UpdateRules.isExpectedInfo(bundleID: "io.evil.other", version: "1.0.4", expectedVersion: "1.0.4")
      && !UpdateRules.isExpectedInfo(bundleID: Config.bundleID, version: "1.0.3", expectedVersion: "1.0.4")
      && !UpdateRules.isExpectedInfo(bundleID: Config.bundleID, version: "1.0.5", expectedVersion: "1.0.4")
      && !UpdateRules.isExpectedInfo(bundleID: Config.bundleID, version: nil, expectedVersion: "1.0.4"))
check("update: only update download folders count as leftovers",
      UpdateRules.isUpdateFolder(Config.updateFolderPrefix + "ABC") && !UpdateRules.isUpdateFolder(Config.updateFolderPrefix)
      && !UpdateRules.isUpdateFolder("Other-" + Config.updateFolderPrefix + "x"))
check("update: the next start knows whether the update came up",
      UpdateRules.updateApplied(expected: "1.0.4", running: "1.0.4") && !UpdateRules.updateApplied(expected: "1.0.4", running: "1.0.3")
      && UpdateRules.updateApplied(expected: "1.0.4", running: "1.0.5"))
check("version: same number written differently", UpdateRules.sameVersion("1.0", "1.0.0")
      && UpdateRules.sameVersion("v1.0.4", "1.0.4") && !UpdateRules.sameVersion("1.0.4", "1.0.3")
      && !UpdateRules.sameVersion("x", "x"))

check("update addresses point at the installer's repository",
      installerValue("REPO").map { repo in
          [Config.releaseAPIURL, Config.releaseDownloadPrefix].allSatisfy { $0.contains(repo) }
      } == true)
check("the app downloads the zip install.sh downloads", installerValue("ZIP_NAME") == Config.releaseZipName)
let installerText = (try? String(contentsOfFile: "install.sh", encoding: .utf8)) ?? ""
check("install.sh installs the version this repository is (pinned, with a real SHA-256, never \"latest\")",
      { () -> Bool in
          let lines = installerText.components(separatedBy: "\n")
          func setting(_ name: String) -> String {
              lines.first { $0.hasPrefix("\(name)=\"") }.map { String($0.dropFirst(name.count + 2).dropLast()) } ?? ""
          }
          return setting("VERSION") == plist?["CFBundleShortVersionString"] as? String
              && setting("ZIP_SHA256").range(of: #"^[0-9a-f]{64}$"#, options: .regularExpression) != nil
              && installerText.contains(#"ZIP_URL="https://github.com/$REPO/releases/download/v$VERSION/$ZIP_NAME""#)
              && !installerText.contains("releases/latest")
      }())
do {
    let plist = NSDictionary(contentsOfFile: "Resources/Info.plist")
    let minimum = plist?["LSMinimumSystemVersion"] as? String
    let built = builder.components(separatedBy: "\n").first { $0.hasPrefix("MIN_MACOS=") }
    let major = minimum?.split(separator: ".").first.map(String.init) ?? "?"
    check("the minimum macOS the build targets is the one Info.plist says (an update checks that one), and install.sh's",
          minimum != nil && built == "MIN_MACOS=\"\(minimum ?? "")\""
          && installerText.contains("(( macos_major >= \(major) ))") && installerText.contains("needs macOS \(major) or newer"))
}
check("uninstall removes the rule files and undoes the records the app writes",
      installerText.contains("SUDOERS_DIR=\"\(Config.sudoersFolder)\"")
      && installerText.contains("\"$SUDOERS_DIR/\(Config.sudoersFilePrefix)$(id -u)\"")
      && URL(fileURLWithPath: Config.legacySudoersFile).deletingLastPathComponent().path == Config.sudoersFolder
      && installerText.contains("LEGACY_RULE=\"$SUDOERS_DIR/\(URL(fileURLWithPath: Config.legacySudoersFile).lastPathComponent)\"")
      && installerText.contains(SettingsKeys.sleepOwedAfterUpdate)
      && installerText.contains(SettingsKeys.sleepDisabledByLockjaw) && installerText.contains(SettingsKeys.lowPowerSourceByLockjaw)
      && installerText.contains(SettingsKeys.dimmedBrightness) && installerText.contains(SettingsKeys.dimmedDisplay))
/// One function of install.sh, as text (to run it with stand-ins for sudo and defaults).
/// Stand-ins for the tools that change this Mac, first on every install.sh trial's PATH: a
/// trial that reaches one past its own shell-function stand-ins (nohup sudo, env, xargs…)
/// gets this instead, which notes it and fails (checked after the trials).
/// Every tool a trial must never really start. Each has a stand-in on PATH (id excepted: it
/// proves the sandbox works) and is refused by path in the text guard; one list for all three.
let blockedTools = ["/usr/bin/sudo", "/usr/bin/pmset", "/usr/bin/defaults", "/usr/bin/tccutil", "/usr/bin/osascript",
                    "/bin/launchctl", "/usr/bin/killall", "/usr/bin/pkill", "/usr/bin/open", "/usr/bin/security",
                    "/usr/bin/sfltool", "/usr/bin/shortcuts", "/usr/libexec/authopen", "/usr/bin/id"]
let standInTools = blockedTools.map { ($0 as NSString).lastPathComponent }.filter { $0 != "id" }

let stubBin: URL = {
    let folder = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-stubs-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for tool in standInTools {
        let stub = folder.appendingPathComponent(tool)
        try? "#!/bin/sh\necho \"\(tool) $*\" >> '\(folder.path)/reached'\nexit 1\n".write(to: stub, atomically: true, encoding: .utf8)
        runTool("/bin/chmod", ["+x", stub.path])
    }
    return folder
}()

/// The real tools that change this Mac (and id, used to prove the sandbox works): an install.sh
/// trial runs in a sandbox that won't start them, however a function reaches them (full path,
/// `env -i`, a PATH of its own). The stand-ins above and the shell functions below then answer.
/// Temp, by its real path (the sandbox matches real paths: /private/var/…, not /var/…); the
/// trials may write only here, signal only themselves, and never use the network.
let realTemp = URL(fileURLWithPath: FileManager.default.temporaryDirectory.path).resolvingSymlinksInPath().path
let trialSandbox = "(version 1)(allow default)(deny process-exec "
    + blockedTools.map { "(literal \"\($0)\")" }.joined(separator: " ") + ")"
    + "(deny file-write* (require-not (subpath \"\(realTemp)\")))"
    + "(allow file-write* (literal \"/dev/null\") (literal \"/dev/stdout\") (literal \"/dev/stderr\") (regex #\"^/dev/fd/\")"
    + " (subpath \"/private/tmp\") (subpath \"/private/var/folders\"))"
    + "(deny signal)(allow signal (target same-sandbox))(deny network*)"
let outsideProbe = FileManager.default.homeDirectoryForCurrentUser
    .appendingPathComponent("Library/Caches/lockjaw-sandbox-probe-\(UUID().uuidString)")
var trialSandboxFailed = false

/// Runs one install.sh trial in that sandbox; not at all if the sandbox can't be shown to work
/// (or a stand-in is missing), which fails the safety check below.
func runInstallerTrial(_ script: String) {
    let standInsReady = standInTools.allSatisfy { FileManager.default.isExecutableFile(atPath: stubBin.appendingPathComponent($0).path) }
        && blockedTools.allSatisfy { FileManager.default.isExecutableFile(atPath: $0) || !FileManager.default.fileExists(atPath: $0) }
    // (The proof: the real id is refused, a write outside temp fails, and one inside works.)
    let proof = "/usr/bin/id >/dev/null 2>&1; [ $? -eq 126 ] && ! : 2>/dev/null > '\(outsideProbe.path)' "
        + "&& : > '\(realTemp)/lockjaw-sandbox-ok-$$' && rm -f '\(realTemp)/lockjaw-sandbox-ok-$$'"
    let sandboxWorks = runTool("/usr/bin/sandbox-exec", ["-p", trialSandbox, "/bin/bash", "-c", proof]) == 0
        && !FileManager.default.fileExists(atPath: outsideProbe.path)
    try? FileManager.default.removeItem(at: outsideProbe)
    guard standInsReady, sandboxWorks else {
        trialSandboxFailed = true
        return
    }
    // (No terminal input: a trial that asks a question gets end-of-input and fails, not a hang.)
    runTool("/usr/bin/sandbox-exec", ["-p", trialSandbox, "/bin/bash", "-c", script], input: FileHandle.nullDevice)
}

/// The trials also stand in for sudo, defaults and tccutil with shell functions; a function
/// that reaches a tool by its path would get past both, so it's refused (the trial then fails
/// instead of running).
func installerFunction(_ name: String) -> String {
    let lines = installerText.components(separatedBy: "\n")
    guard let start = lines.firstIndex(where: { $0.hasPrefix("\(name)() {") }),
          let end = lines[start...].firstIndex(of: "}") else { return "false" }
    let text = lines[start...end].joined(separator: "\n")
    // Only what runs is scanned: comments go, and so does quoted text that is only words (no
    // `$(…)` or backtick inside, and not a quoted path that would be run as a command).
    func runnable(_ line: String) -> String {
        var code = line.replacingOccurrences(of: #"(^|\s)#.*$"#, with: "", options: .regularExpression)
        for quoted in [#""(\\.|[^"\\])*""#, #"'[^']*'"#] {
            code = code.replacingOccurrences(of: quoted, with: "\"\"", options: .regularExpression,
                                             range: nil, keepingWhere: { !$0.contains("$(") && !$0.contains("`") && !$0.dropFirst().hasPrefix("/") })
        }
        return code
    }
    let code = lines[start...end].map(runnable)
    // (pmset by its path is right after sudo, which the trials stand in for: the pmset rule below.)
    let bypasses = standInTools.filter { $0 != "pmset" }.flatMap { ["/\($0) ", "/\($0)\"", "command \($0)", "env \($0)"] }
        + ["command -p", "builtin ", "env -"]
    let bypassWords = [#"(^|[\s;&|(`])which\s"#, #"(^|[\s;&|(])(export\s+|local\s+)?PATH="#]
    // (pmset only ever runs through sudo, which the trials stand in for.)
    let pmsetAlone = code.contains { line in
        guard line.contains("pmset") else { return false }
        let parts = line.components(separatedBy: "pmset").dropLast()
        return parts.contains { !($0.hasSuffix("sudo /usr/bin/") || $0.hasSuffix("sudo -n /usr/bin/")) }
    }
    let refused = code.contains { line in
        bypasses.contains { line.contains($0) }
            || bypassWords.contains { line.range(of: $0, options: .regularExpression) != nil }
    }
    return refused || pmsetAlone ? "false" : text
}

extension String {
    /// replacingOccurrences, but only for the matches `keepingWhere` says to replace.
    func replacingOccurrences(of pattern: String, with replacement: String, options: String.CompareOptions,
                              range: Range<String.Index>?, keepingWhere replace: (Substring) -> Bool) -> String {
        var result = ""
        var rest = self[...]
        while let found = rest.range(of: pattern, options: options) {
            result += rest[..<found.lowerBound]
            result += replace(rest[found]) ? replacement : String(rest[found])
            rest = rest[found.upperBound...]
            if found.isEmpty { break }
        }
        return result + rest
    }
}

/// Runs install.sh's lid undo for real (under its own `set -euo pipefail`), with sudo and
/// defaults standing in (they write what they were asked to a log) and the rule folder in a
/// temp folder; returns the log and LID_FAILED.
func uninstallLidTrial(sleepOff: Bool = false, lowPower: String? = nil, rules: Bool = false,
                       accountRuleOnly: Bool = false, legacyRuleOnly: Bool = false,
                       sudoWorks: Bool = true) -> (log: [String], failed: Bool, said: String) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-uninstall-\(UUID().uuidString)")
    let folder = root.appendingPathComponent("sudoers.d")
    try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let log = root.appendingPathComponent("log")
    let result = root.appendingPathComponent("failed")
    let said = root.appendingPathComponent("said")
    let accountRule = "\(Config.sudoersFilePrefix)4000000000"
    let legacyRule = URL(fileURLWithPath: Config.legacySudoersFile).lastPathComponent
    let ruleFiles = rules ? [accountRule, legacyRule] : accountRuleOnly ? [accountRule] : legacyRuleOnly ? [legacyRule] : []
    do {
        for name in ruleFiles {
            try? "x".write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
        }
    }
    let script = """
    set -euo pipefail
    export PATH='\(stubBin.path)':"$PATH"
    BUNDLE_ID=check.lockjaw.\(UUID().uuidString); LID_FAILED=0; SUDOERS_DIR='\(folder.path)'; HOME='\(root.path)'
    step() { echo "step" >> '\(log.path)'; }
    tccutil() { :; }
    id() { echo 4000000000; }
    sudo() { echo "sudo $*" >> '\(log.path)'; return \(sudoWorks ? 0 : 1); }
    defaults() {
        case "$1" in
            read) case "$3" in
                \(SettingsKeys.sleepDisabledByLockjaw)) \(sleepOff ? "echo 1" : "return 1") ;;
                \(SettingsKeys.lowPowerSourceByLockjaw)) \(lowPower.map { "echo \($0)" } ?? "return 1") ;;
                *) return 1 ;; esac ;;
            delete) echo "forget $3" >> '\(log.path)' ;;
        esac
    }
    \(installerFunction("remove_lid_rule"))
    remove_lid_rule > '\(said.path)'
    echo $LID_FAILED > '\(result.path)'

    """
    runInstallerTrial(script)
    let logged = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    let failed = ((try? String(contentsOf: result, encoding: .utf8)) ?? "").hasPrefix("1")
    return (logged.map { $0.replacingOccurrences(of: folder.path, with: "RULES") }, failed,
            ((try? String(contentsOf: said, encoding: .utf8)) ?? "").replacingOccurrences(of: folder.path, with: "RULES"))
}
let legacyName = URL(fileURLWithPath: Config.legacySudoersFile).lastPathComponent
let records = ["forget \(SettingsKeys.dimmedBrightness)", "forget \(SettingsKeys.dimmedDisplay)",
               "forget \(SettingsKeys.sleepOwedAfterUpdate)", "forget \(SettingsKeys.updateExpectedVersion)"]
let removeRules = ["sudo /bin/rm -f RULES/\(Config.sudoersFilePrefix)4000000000", "sudo /bin/rm -f RULES/\(legacyName)"]
let uninstallAll = uninstallLidTrial(sleepOff: true, lowPower: "b", rules: true)
let uninstallRefused = uninstallLidTrial(sleepOff: true, lowPower: "b", rules: true, sudoWorks: false)
let uninstallNothing = uninstallLidTrial()
let uninstallRulesOnly = uninstallLidTrial(rules: true)
let uninstallLowPowerOnly = uninstallLidTrial(lowPower: "c")
let uninstallRulesRefused = uninstallLidTrial(rules: true, sudoWorks: false)
let uninstallLowPowerRefused = uninstallLidTrial(lowPower: "c", sudoWorks: false)
let uninstallOddLowPower = uninstallLidTrial(lowPower: "x")
let uninstallSleepOnly = uninstallLidTrial(sleepOff: true)
let uninstallAccountRuleOnly = uninstallLidTrial(accountRuleOnly: true)
let uninstallLegacyRuleOnly = uninstallLidTrial(legacyRuleOnly: true)
let uninstallSleepRefused = uninstallLidTrial(sleepOff: true, sudoWorks: false)
check("uninstall puts sleep and Low Power Mode back before forgetting them, removes the rule files, and keeps the records if it can't",
      uninstallAll.log == records + ["step", "sudo /usr/bin/pmset -b lowpowermode 0", "forget \(SettingsKeys.lowPowerSourceByLockjaw)",
                                     "sudo /usr/bin/pmset -a disablesleep 0", "forget \(SettingsKeys.sleepDisabledByLockjaw)"] + removeRules
      && !uninstallAll.failed
      && uninstallRefused.failed
      && !uninstallRefused.log.contains("forget \(SettingsKeys.sleepDisabledByLockjaw)")
      && !uninstallRefused.log.contains("forget \(SettingsKeys.lowPowerSourceByLockjaw)")
      && uninstallNothing.log == records && !uninstallNothing.failed
      && uninstallRulesOnly.log == records + ["step"] + removeRules
      && uninstallLowPowerOnly.log == records + ["step", "sudo /usr/bin/pmset -c lowpowermode 0",
                                                 "forget \(SettingsKeys.lowPowerSourceByLockjaw)"]
      && uninstallRulesRefused.failed
      && uninstallLowPowerRefused.failed
      && !uninstallLowPowerRefused.log.contains("forget \(SettingsKeys.lowPowerSourceByLockjaw)")
      && uninstallOddLowPower.log == records + ["step"]   // only "c" or "b" ever reach sudo
      && uninstallSleepOnly.log == records + ["step", "sudo /usr/bin/pmset -a disablesleep 0",
                                              "forget \(SettingsKeys.sleepDisabledByLockjaw)"]
      && !uninstallSleepOnly.failed
      // (each rule file alone is enough to start the undo: the usual clean-quit uninstall)
      && uninstallAccountRuleOnly.log == records + ["step", removeRules[0]] && !uninstallAccountRuleOnly.failed
      && uninstallLegacyRuleOnly.log == records + ["step", removeRules[1]] && !uninstallLegacyRuleOnly.failed
      && uninstallSleepRefused.failed
      && !uninstallSleepRefused.log.contains("forget \(SettingsKeys.sleepDisabledByLockjaw)"))
check("uninstall says the command to run for each step it couldn't do",
      uninstallSleepRefused.said.contains("Run: sudo pmset -a disablesleep 0")
      && uninstallLowPowerRefused.said.contains("Run: sudo pmset -c lowpowermode 0")
      && uninstallRulesRefused.said.contains("Run: sudo rm -f RULES/\(Config.sudoersFilePrefix)4000000000")
      && !uninstallAll.said.contains("Run:"))
/// Runs install.sh's uninstall() with its steps standing in (they note that they ran, and
/// can fail); returns what ran and what it said.
func uninstallFlowTrial(lidFails: Bool = false, appFails: Bool = false) -> (ran: [String], said: String) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-uninstall-flow-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let log = root.appendingPathComponent("log")
    let said = root.appendingPathComponent("said")
    let script = """
    set -euo pipefail
    export PATH='\(stubBin.path)':"$PATH"
    APP_NAME=x; LEGACY_APP_NAME=y; BUNDLE_ID=z; LEGACY_BUNDLE_ID=w; REMOVE_FAILED=0; LID_FAILED=0
    HOME='\(root.path)'
    step() { :; }
    defaults() { :; }; sudo() { return 1; }; tccutil() { :; }; pgrep() { return 1; }
    remove_lid_rule() { echo lid >> '\(log.path)'; \(lidFails ? "LID_FAILED=1" : ":"); }
    remove_app() { echo "app $1" >> '\(log.path)'; \(appFails ? "REMOVE_FAILED=1" : ":"); }
    reset_permissions() { echo "perm $1" >> '\(log.path)'; }
    \(installerFunction("uninstall"))
    uninstall > '\(said.path)' 2>&1 || true

    """
    runInstallerTrial(script)
    let ran = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    return (ran, (try? String(contentsOf: said, encoding: .utf8)) ?? "")
}
do {
    // The real reset_permissions: both permissions, for the app it's given.
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-perms-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let log = root.appendingPathComponent("log")
    let script = """
    set -euo pipefail
    export PATH='\(stubBin.path)':"$PATH"
    tccutil() { echo "tccutil $*" >> '\(log.path)'; }
    \(installerFunction("reset_permissions"))
    reset_permissions some.app.id

    """
    runInstallerTrial(script)
    let ran = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    check("uninstall resets both Accessibility and Input Monitoring for an app",
          ran == ["tccutil reset Accessibility some.app.id", "tccutil reset ListenEvent some.app.id"])
}
do {
    // install.sh refuses to uninstall while Lockjaw runs (its lid rule may be in use).
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-running-\(UUID().uuidString)")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    let log = root.appendingPathComponent("log")
    let script = """
    set -euo pipefail
    export PATH='\(stubBin.path)':"$PATH"
    APP_NAME=x; LEGACY_APP_NAME=y; HOME='\(root.path)'
    fail() { echo "fail" >> '\(log.path)'; exit 1; }
    usage() { :; }; step() { :; }
    uname() { echo Darwin; }; sw_vers() { echo 99.0; }
    pgrep() { return 0; }   # running
    uninstall() { echo uninstall >> '\(log.path)'; }
    \(installerFunction("main"))
    main --uninstall

    """
    runInstallerTrial(script)
    let ran = ((try? String(contentsOf: log, encoding: .utf8)) ?? "").split(separator: "\n").map(String.init)
    check("uninstall refuses while Lockjaw is running (nothing is removed)", ran == ["fail"])
}
let flowClean = uninstallFlowTrial()
let flowLidFails = uninstallFlowTrial(lidFails: true)
let flowAppFails = uninstallFlowTrial(appFails: true)
check("uninstall runs the lid undo, removes both apps and resets both apps' permissions", flowClean.ran.contains("lid")
      && flowClean.ran.contains("app x") && flowClean.ran.contains("app y")
      && flowClean.ran.contains("perm z") && flowClean.ran.contains("perm w"))
check("uninstall says \"Partly uninstalled\" (never \"Uninstalled.\") when a step failed",
      flowClean.said.contains("Uninstalled.") && !flowClean.said.contains("Partly")
      && flowLidFails.said.contains("Partly uninstalled: run the command(s)") && !flowLidFails.said.contains("Uninstalled.")
      && flowAppFails.said.contains("Partly uninstalled: remove the app(s)") && !flowAppFails.said.contains("Uninstalled."))

/// Runs install.sh's remove_app for real on a made-up app name in a temp home folder (the
/// real /Applications has no app by that name, so nothing real is touched). `stuck`: which
/// copy holds a folder it can't delete (0 the app, 1 its .previous). Returns which copies are
/// left and REMOVE_FAILED.
func removeAppTrial(stuck: Int? = nil, withoutApp: Bool = false) -> (left: [Bool], failed: Bool) {
    let home = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-remove-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: home) }
    let name = "LockjawCheck\(UUID().uuidString.prefix(8))"
    let apps = home.appendingPathComponent("Applications")
    let copies = ["\(name).app", "\(name).app.previous", "\(name).app.new"].map { apps.appendingPathComponent($0) }
    for copy in copies.dropFirst(withoutApp ? 1 : 0) {
        try? FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
    }
    if let stuck {
        let folder = copies[stuck].appendingPathComponent("stuck")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? "x".write(to: folder.appendingPathComponent("file"), atomically: true, encoding: .utf8)
        runTool("/bin/chmod", ["555", folder.path])
    }
    defer { runTool("/bin/chmod", ["-R", "u+w", home.path]) }
    let result = home.appendingPathComponent("failed")
    let script = """
    set -euo pipefail
    export PATH='\(stubBin.path)':"$PATH"
    HOME='\(home.path)'; REMOVE_FAILED=0; LSREGISTER=/nonexistent
    \(installerFunction("remove_app"))
    remove_app '\(name)' > /dev/null 2>&1
    echo $REMOVE_FAILED > '\(result.path)'

    """
    runInstallerTrial(script)
    // (No result file means the function stopped the script: that's a failure of the trial.)
    let text = (try? String(contentsOf: result, encoding: .utf8)) ?? ""
    return (copies.map { FileManager.default.fileExists(atPath: $0.path) }, text.hasPrefix("1") || text.isEmpty)
}
let removedApp = removeAppTrial()
let stuckLeftover = removeAppTrial(stuck: 1)
let stuckApp = removeAppTrial(stuck: 0)
let onlyLeftovers = removeAppTrial(withoutApp: true)   // after exit 5: the app itself is gone

/// The pinned release in install.sh: `VERSION="…"` and `ZIP_SHA256="…"`.
func installerSetting(_ name: String) -> String {
    installerText.components(separatedBy: "\n").first { $0.hasPrefix("\(name)=\"") }
        .map { String($0.dropFirst(name.count + 2).dropLast()) } ?? ""
}
/// install.sh's download step (release mode) on a zip made here, with curl standing in: what
/// it installs, or that it refused. `zipVersion`/`zipID` go inside the app; `pinSum` false
/// pins a checksum that isn't the zip's.
func getAppTrial(zipVersion: String, zipID: String = Config.bundleID, pinSum: Bool = true)
    -> (built: Bool, failed: Bool) {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-getapp-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: root) }
    let contents = root.appendingPathComponent("src/Lockjaw.app/Contents")
    let work = root.appendingPathComponent("work")
    try? FileManager.default.createDirectory(at: contents, withIntermediateDirectories: true)
    try? FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
    let plist = ["CFBundleShortVersionString": zipVersion, "CFBundleIdentifier": zipID] as NSDictionary
    plist.write(to: contents.appendingPathComponent("Info.plist"), atomically: true)
    let zip = root.appendingPathComponent("release.zip")
    runTool("/usr/bin/ditto", ["-c", "-k", "--keepParent", root.appendingPathComponent("src/Lockjaw.app").path, zip.path])
    let sum = sha256Hex(of: zip)
    let log = root.appendingPathComponent("log")
    let script = """
    set -euo pipefail
    export PATH='\(stubBin.path)':"$PATH"
    APP_NAME=Lockjaw; BUNDLE_ID='\(Config.bundleID)'; VERSION='\(installerSetting("VERSION"))'
    ZIP_NAME=Lockjaw-macOS.zip; ZIP_URL=x; ZIP_SHA256='\(pinSum ? sum : String(repeating: "0", count: 64))'; BUILT=""
    step() { :; }
    fail() { echo "failed" > '\(log.path)'; exit 1; }
    curl() { local out=""; while [ $# -gt 0 ]; do [ "$1" = "-o" ] && out="$2"; shift; done; cp '\(zip.path)' "$out"; }
    \(installerFunction("get_app"))
    get_app release '\(work.path)'
    echo "built $BUILT" > '\(log.path)'

    """
    runInstallerTrial(script)
    let text = (try? String(contentsOf: log, encoding: .utf8)) ?? ""
    return (text.hasPrefix("built ") && text.contains("Lockjaw.app"), text.hasPrefix("failed"))
}
func sha256Hex(of file: URL) -> String {
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/shasum")
    process.arguments = ["-a", "256", file.path]
    let pipe = Pipe()
    process.standardOutput = pipe
    guard (try? process.run()) != nil else { return "" }
    process.waitUntilExit()
    let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
    return String(out.prefix(64))
}
let pinned = installerSetting("VERSION")
let rightZip = getAppTrial(zipVersion: pinned)
let otherZip = getAppTrial(zipVersion: pinned, pinSum: false)
let olderInside = getAppTrial(zipVersion: "1.0.0")
let otherApp = getAppTrial(zipVersion: pinned, zipID: "com.example.other")
check("the install command takes only the pinned zip: right checksum, version and app ID, nothing else",
      rightZip.built && !rightZip.failed && otherZip.failed && !otherZip.built
      && olderInside.failed && !olderInside.built && otherApp.failed && !otherApp.built)
check("no install.sh trial reached a real system tool (sudo, defaults, tccutil, pmset…), and each ran sandboxed",
      !trialSandboxFailed && !FileManager.default.fileExists(atPath: stubBin.appendingPathComponent("reached").path))
try? FileManager.default.removeItem(at: stubBin)
check("install and uninstall remove the app and the copies an interrupted update leaves (and say which one they can't)",
      removedApp.left == [false, false, false] && !removedApp.failed
      && stuckLeftover.left == [false, true, false] && stuckLeftover.failed
      && stuckApp.left == [true, false, false] && stuckApp.failed
      && onlyLeftovers.left == [false, false, false] && !onlyLeftovers.failed
      && UpdateRules.installScript.contains("\"$dest.previous\"") && UpdateRules.installScript.contains("\"$dest.new\""))

// The swap helper, run for real on fake apps in a temp folder (opener and registrar are
// /usr/bin/true, so nothing is opened or registered).
@discardableResult
func runTool(_ path: String, _ arguments: [String], input: FileHandle? = nil) -> Int32 {
    let process = Process()
    if let input { process.standardInput = input }
    process.executableURL = URL(fileURLWithPath: path)
    process.arguments = arguments
    process.standardOutput = FileHandle.nullDevice
    process.standardError = FileHandle.nullDevice
    guard (try? process.run()) != nil else { return -1 }
    process.waitUntilExit()
    return process.terminationStatus
}
func fakeApp(at app: URL, marker: String, identifier: String = Config.bundleID) {
    let fileManager = FileManager.default
    let macOS = app.appendingPathComponent("Contents/MacOS")
    try? fileManager.createDirectory(at: macOS, withIntermediateDirectories: true)
    let info: NSDictionary = ["CFBundleIdentifier": Config.bundleID, "CFBundleExecutable": "fake",
                              "CFBundleShortVersionString": "9.9.9"]
    info.write(to: app.appendingPathComponent("Contents/Info.plist"), atomically: true)
    try? fileManager.copyItem(atPath: "/usr/bin/true", toPath: macOS.appendingPathComponent("fake").path)
    try? fileManager.createDirectory(at: app.appendingPathComponent("Contents/Resources"), withIntermediateDirectories: true)
    try? marker.write(to: app.appendingPathComponent("Contents/Resources/marker.txt"), atomically: true, encoding: .utf8)
    runTool("/usr/bin/codesign", ["--force", "--sign", "-", "-i", identifier, app.path])
}
func marker(of app: URL) -> String? {
    try? String(contentsOf: app.appendingPathComponent("Contents/Resources/marker.txt"), encoding: .utf8)
}
/// Runs the helper: an installed app ("old") and a staged one ("new", unless left out).
struct SwapResult {
    var status: Int32
    var installed: String?
    var stagedLeft: Bool
    var reopened: Bool
    var previousLeft: Bool
    var reopenedWhileRunning: Bool
    /// What the opener was given ("<app path>", or "-R <path>" to show it in Finder).
    var openedWith: String
    var quarantineLeft: Bool
    var freshLeft: Bool
    var logged: String
    var registered: String
    var alerted: String
}
/// A stand-in for the copy that's quitting. Started right before the helper runs (so the
/// trial's setup time can't use up its life); it ends after `quitsAfter` seconds, or when the
/// trial is over.
func fakeRunningApp(quitsAfter: TimeInterval? = nil) -> () -> Process {
    {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sleep")
        process.arguments = ["60"]
        try? process.run()
        if let quitsAfter { DispatchQueue.global().asyncAfter(deadline: .now() + quitsAfter) { process.terminate() } }
        return process
    }
}
/// The alert the helper asked for (it's shown in the background: waits briefly for it).
func alertedText(_ file: URL, polls: Int = 40) -> String {
    for _ in 0..<polls {
        if let text = try? String(contentsOf: file, encoding: .utf8), !text.isEmpty {
            return text.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        usleep(50_000)
    }
    return ""
}

func swapTrial(stage: Bool = true, tamper: Bool = false, signedAs identifier: String = Config.bundleID,
               waitFor startApp: (() -> Process)? = nil, tries: Int = 5,
               folderName: String = Config.updateFolderPrefix + "check", lockedApplications: Bool = false,
               stuckPrevious: Bool = false, stalePrevious: Bool = false, quarantined: Bool = false,
               staleNew: Bool = false, stuckNew: Bool = false, moveFailsOn: [Int] = [],
               maxWait: Int = 600, copyLosesFile: Bool = false, stuckInstalled: Bool = false) -> SwapResult {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-check-\(UUID().uuidString)")
    let applications = root.appendingPathComponent("Applications")
    defer {
        runTool("/bin/chmod", ["-R", "u+w", root.path])
        try? FileManager.default.removeItem(at: root)
    }
    let dest = applications.appendingPathComponent("\(Config.appName).app")
    let stagedFolder = root.appendingPathComponent(folderName)
    // The "opener" writes a file (and whether the old app was still running), so the check
    // sees whether, and when, the app would be reopened.
    let opened = root.appendingPathComponent("opened")
    let opener = root.appendingPathComponent("opener.sh")
    try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let staged = stagedFolder.appendingPathComponent("\(Config.appName).app")
    fakeApp(at: dest, marker: "old")
    if stuckInstalled {
        // The installed app holds a folder it can't delete: after the swap its put-aside copy stays.
        let stuck = dest.appendingPathComponent("Contents/stuck")
        try? FileManager.default.createDirectory(at: stuck, withIntermediateDirectories: true)
        try? "x".write(to: stuck.appendingPathComponent("file"), atomically: true, encoding: .utf8)
        runTool("/bin/chmod", ["555", stuck.path])
    }
    try? FileManager.default.createDirectory(at: stagedFolder, withIntermediateDirectories: true)
    if stage { fakeApp(at: staged, marker: "new", identifier: identifier) }
    if tamper { try? "changed".write(to: staged.appendingPathComponent("Contents/Resources/marker.txt"), atomically: true, encoding: .utf8) }
    if quarantined { runTool("/usr/bin/xattr", ["-w", "com.apple.quarantine", "0081;0;Check;", staged.path]) }
    if stalePrevious { fakeApp(at: URL(fileURLWithPath: dest.path + ".previous"), marker: "stale") }
    if staleNew { fakeApp(at: URL(fileURLWithPath: dest.path + ".new"), marker: "stale") }
    if stuckNew {
        let stuck = URL(fileURLWithPath: dest.path + ".new/stuck")
        try? FileManager.default.createDirectory(at: stuck, withIntermediateDirectories: true)
        try? "x".write(to: stuck.appendingPathComponent("file"), atomically: true, encoding: .utf8)
        runTool("/bin/chmod", ["555", stuck.path])
    }
    if stuckPrevious {
        // An old put-aside copy the helper can't remove (a folder inside it is read-only).
        let stuck = URL(fileURLWithPath: dest.path + ".previous/stuck")
        try? FileManager.default.createDirectory(at: stuck, withIntermediateDirectories: true)
        try? "x".write(to: stuck.appendingPathComponent("file"), atomically: true, encoding: .utf8)
        runTool("/bin/chmod", ["555", stuck.path])
    }
    if lockedApplications { runTool("/bin/chmod", ["555", applications.path]) }
    let gonePid = Int32.max   // no process has this number (macOS pids stay far below it)
    let running = startApp?()
    let target = running?.processIdentifier ?? gonePid
    try? "#!/bin/sh\nif kill -0 \(target) 2>/dev/null; then s=running; else s=gone; fi\necho \"$s $*\" > '\(opened.path)'\n"
        .write(to: opener, atomically: true, encoding: .utf8)
    runTool("/bin/chmod", ["+x", opener.path])
    // The "logger" writes what the helper would send to the system log.
    let logged = root.appendingPathComponent("logged")
    let logger = root.appendingPathComponent("logger.sh")
    try? "#!/bin/sh\necho \"$*\" >> '\(logged.path)'\n".write(to: logger, atomically: true, encoding: .utf8)
    runTool("/bin/chmod", ["+x", logger.path])
    // The "registrar" notes the app it was told about; the "mover" can fail its Nth rename.
    let registered = root.appendingPathComponent("registered")
    let registrar = root.appendingPathComponent("registrar.sh")
    try? "#!/bin/sh\necho \"$*\" > '\(registered.path)'\n".write(to: registrar, atomically: true, encoding: .utf8)
    runTool("/bin/chmod", ["+x", registrar.path])
    let moves = root.appendingPathComponent("moves")
    let mover = root.appendingPathComponent("mover.sh")
    let failing = moveFailsOn.map(String.init).joined(separator: " ")
    try? """
    #!/bin/sh
    n=$(( $(cat '\(moves.path)' 2>/dev/null || echo 0) + 1 )); echo $n > '\(moves.path)'
    case " \(failing) " in *" $n "*) exit 1 ;; esac
    exec \(Config.moveTool) "$@"

    """.write(to: mover, atomically: true, encoding: .utf8)
    runTool("/bin/chmod", ["+x", mover.path])
    // The "copier" is ditto; it can lose a file from the copy (the copy must then fail its check).
    let copier = root.appendingPathComponent("copier.sh")
    let lose = copyLosesFile ? "/bin/rm -f \"$2/Contents/Resources/marker.txt\"" : ":"
    try? "#!/bin/sh\n\(Config.copyTool) \"$@\" || exit 1\n\(lose)\n".write(to: copier, atomically: true, encoding: .utf8)
    runTool("/bin/chmod", ["+x", copier.path])
    // The "alerter" notes the alert it would show.
    let alerted = root.appendingPathComponent("alerted")
    let alerter = root.appendingPathComponent("alerter.sh")
    try? "#!/bin/sh\necho \"$*\" > '\(alerted.path)'\n".write(to: alerter, atomically: true, encoding: .utf8)
    runTool("/bin/chmod", ["+x", alerter.path])
    let arguments = UpdateRules.helperArguments(pid: target, stagedApp: staged.path, installedApp: dest.path,
                                                tries: tries, pause: 0.01, opener: opener.path, registrar: registrar.path,
                                                maxWaitSeconds: maxWait, logger: logger.path, mover: mover.path,
                                                copier: copier.path, alerter: alerter.path)
    let status = runTool(Config.shellTool, ["-c", UpdateRules.installScript, "check"] + arguments)
    running?.terminate()
    let quarantineLeft = runTool("/usr/bin/xattr", ["-p", "com.apple.quarantine", dest.path]) == 0
    let openedText = (try? String(contentsOf: opened, encoding: .utf8)) ?? ""
    return SwapResult(status: status, installed: marker(of: dest),
                      stagedLeft: FileManager.default.fileExists(atPath: stagedFolder.path),
                      reopened: !openedText.isEmpty,
                      previousLeft: FileManager.default.fileExists(atPath: dest.path + ".previous"),
                      reopenedWhileRunning: openedText.hasPrefix("running"),
                      openedWith: String(openedText.drop { $0 != " " }.dropFirst())
                        .trimmingCharacters(in: .whitespacesAndNewlines),
                      quarantineLeft: quarantineLeft,
                      freshLeft: FileManager.default.fileExists(atPath: dest.path + ".new"),
                      logged: (try? String(contentsOf: logged, encoding: .utf8)) ?? "",
                      registered: (try? String(contentsOf: registered, encoding: .utf8)) ?? "",
                      // (only exit 5 alerts; the others get a short look that nothing was shown)
                      alerted: alertedText(alerted, polls: status == 5 ? 40 : 6))
}
let swapped = swapTrial(quarantined: true)
let stuck = swapTrial(stuckPrevious: true)
check("update swap: the new app goes in (no download quarantine), the staged folder is removed, it reopens",
      swapped.status == 0 && swapped.installed == "new" && !swapped.stagedLeft && swapped.reopened && !swapped.previousLeft
      && !swapped.freshLeft && !swapped.quarantineLeft)
check("update swap: Finder is told about the swapped app",
      swapped.registered.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("-f /")
      && swapped.registered.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("/\(Config.appName).app"))
let staleNew = swapTrial(staleNew: true)
check("update swap: an old new-copy left by an earlier try is removed first",
      staleNew.status == 0 && staleNew.installed == "new" && !staleNew.freshLeft)
let stuckNew = swapTrial(stuckNew: true)
check("update swap: an old new-copy that can't be removed stops the swap; the app stays and reopens",
      stuckNew.status == 6 && stuckNew.installed == "old" && stuckNew.reopened)
let firstMoveFails = swapTrial(moveFailsOn: [1])
check("update swap: if the installed app can't be renamed aside, nothing changes and it's reopened",
      firstMoveFails.status == 6 && firstMoveFails.installed == "old" && firstMoveFails.reopened
      && !firstMoveFails.freshLeft && !firstMoveFails.previousLeft)
let secondMoveFails = swapTrial(moveFailsOn: [2])
check("update swap: if the new app can't be renamed in, the old one is renamed back and reopened",
      secondMoveFails.status == 7 && secondMoveFails.installed == "old" && secondMoveFails.reopened
      && !secondMoveFails.freshLeft && !secondMoveFails.previousLeft)
let backFails = swapTrial(moveFailsOn: [2, 3])
check("update swap: if even renaming back fails, the old copy is kept as .previous and shown",
      backFails.status == 5 && backFails.previousLeft && backFails.reopened && !backFails.stagedLeft
      && backFails.logged.contains("update.helper exit=5")
      && backFails.alerted == "-e \(UpdateRules.brokenSwapAlert)")
check("update swap: no alert when the old app was left or put back and reopened (exits 0, 6, 7)",
      swapped.alerted.isEmpty && firstMoveFails.alerted.isEmpty && secondMoveFails.alerted.isEmpty)
check("update swap: the exit-5 alert fits in the script's single quotes",
      !UpdateRules.brokenSwapAlert.contains("'") && UpdateRules.brokenSwapAlert.hasPrefix("display alert "))
let previousStuck = swapTrial(stuckInstalled: true)
check("update swap: an old copy it can't delete after a good swap is logged (later updates would stop at it)",
      previousStuck.status == 0 && previousStuck.installed == "new" && previousStuck.previousLeft
      && previousStuck.logged.contains("update.helper previous-left")
      && previousStuck.logged.contains("update.helper exit=0"))
do {
    let sonoma = OperatingSystemVersion(majorVersion: 14, minorVersion: 2, patchVersion: 1)
    let arm = 0x0100000c, intel = 0x01000007
    check("update: an app this Mac can't run (newer macOS, missing processor) is refused before the swap",
          UpdateRules.runsHere(minimumSystem: "14.0", running: sonoma, architectures: [arm, intel], current: arm)
          && UpdateRules.runsHere(minimumSystem: "14.2.1", running: sonoma, architectures: [intel], current: intel)
          && UpdateRules.runsHere(minimumSystem: nil, running: sonoma, architectures: [arm], current: arm)
          && UpdateRules.runsHere(minimumSystem: "13", running: sonoma, architectures: [arm], current: arm)
          && !UpdateRules.runsHere(minimumSystem: "14.3", running: sonoma, architectures: [arm], current: arm)
          && !UpdateRules.runsHere(minimumSystem: "15.0", running: sonoma, architectures: [arm], current: arm)
          && !UpdateRules.runsHere(minimumSystem: "14.2.2", running: sonoma, architectures: [arm], current: arm)
          && !UpdateRules.runsHere(minimumSystem: "14.0", running: sonoma, architectures: [arm], current: intel)
          && !UpdateRules.runsHere(minimumSystem: "14.0", running: sonoma, architectures: nil, current: arm)
          && !UpdateRules.runsHere(minimumSystem: "fourteen", running: sonoma, architectures: [arm], current: arm)
          && !UpdateRules.runsHere(minimumSystem: "", running: sonoma, architectures: [arm], current: arm)
          && UpdateRules.runsHere(minimumSystem: "14.2", running: sonoma, architectures: [arm], current: arm)
          && UpdateRules.runsHere(minimumSystem: "14", running: sonoma, architectures: [arm], current: arm)
          && UpdateRules.runsHere(minimumSystem: "14.2.1.0", running: sonoma, architectures: [arm], current: arm))
    let updater = (try? String(contentsOfFile: "Sources/App/Updater.swift", encoding: .utf8)) ?? ""
    check("update: the app really uses the run-here and signature checks (before keeping a download and before the swap)",
          updater.contains("runsHere: { runsOnThisMac(app) }") && updater.contains("UpdateRules.runsHere(")
          && updater.contains("UpdateRules.codesignCheckArguments(")
          && updater.contains("architectures: Bundle(url: app)?.executableArchitectures")
          && updater.contains("guard isExpectedApp(stagedApp, version: version), runsOnThisMac(stagedApp), canReplaceApp else {"))
}
check("update: redirect host suffixes start with a dot (so evilgithub.com doesn't match)",
      Config.updateAllowedHostSuffixes.allSatisfy { $0.hasPrefix(".") })
check("update swap: its exit code goes to the system log",
      swapped.logged.contains("update.helper exit=0") && stuck.logged.contains("update.helper exit=6"))
let stale = swapTrial(stalePrevious: true)
check("update swap: an old put-aside copy left by an earlier try is removed first",
      stale.status == 0 && stale.installed == "new" && !stale.previousLeft)
check("update swap: an old put-aside copy that can't be removed stops the swap; the app stays and reopens",
      stuck.status == 6 && stuck.installed == "old" && stuck.reopened && !stuck.stagedLeft)
let impostor = swapTrial(signedAs: "io.evil.other")
check("update swap: an app signed as anything else is refused, the old one is put back",
      impostor.status == 2 && impostor.installed == "old" && impostor.reopened && !impostor.freshLeft
      && !impostor.previousLeft)
check("update swap: it reopens the installed app (or shows the put-aside copy when even that failed)",
      [swapped, stuck, firstMoveFails, secondMoveFails, impostor].allSatisfy { $0.openedWith.hasSuffix("/\(Config.appName).app") }
      && backFails.openedWith.hasPrefix("-R /") && backFails.openedWith.hasSuffix("/\(Config.appName).app.previous"))
let wrongFolder = swapTrial(waitFor: fakeRunningApp(quitsAfter: 1), folderName: "Applications-other")
let bareFolder = swapTrial(folderName: Config.updateFolderPrefix)
check("update swap: it refuses to touch a folder that isn't an update download, and reopens the app",
      wrongFolder.status == 3 && wrongFolder.installed == "old" && wrongFolder.stagedLeft && wrongFolder.reopened
      && !wrongFolder.reopenedWhileRunning
      && bareFolder.status == 3)
// The app's own signature check, run for real: Lockjaw's fake passes, another's doesn't.
let signRoot = FileManager.default.temporaryDirectory.appendingPathComponent("lockjaw-sign-\(UUID().uuidString)")
fakeApp(at: signRoot.appendingPathComponent("Good.app"), marker: "x")
fakeApp(at: signRoot.appendingPathComponent("Other.app"), marker: "x", identifier: "io.evil.other")
check("update: the app's signature check passes Lockjaw and refuses anything else",
      runTool("/usr/bin/codesign", UpdateRules.codesignCheckArguments(signRoot.appendingPathComponent("Good.app").path)) == 0
      && runTool("/usr/bin/codesign", UpdateRules.codesignCheckArguments(signRoot.appendingPathComponent("Other.app").path)) != 0)
try? FileManager.default.removeItem(at: signRoot)
let tampered = swapTrial(tamper: true)
check("update swap: a changed app fails its signature, the old one is put back",
      tampered.status == 2 && tampered.installed == "old" && !tampered.stagedLeft)
let missing = swapTrial(stage: false)
check("update swap: a missing staged app leaves the old one in place", missing.status == 2 && missing.installed == "old")
// It "quits" well after the helper has used up its tries.
let late = swapTrial(waitFor: fakeRunningApp(quitsAfter: 3), tries: 2)
check("update swap: if the app is slow to quit, nothing is swapped and it's reopened as it was",
      late.status == 1 && late.installed == "old" && !late.stagedLeft && late.reopened && !late.reopenedWhileRunning)
let quitsInTime = swapTrial(waitFor: fakeRunningApp(quitsAfter: 0.5), tries: 300)
check("update swap: it waits for the running app to quit, then swaps and reopens it",
      quitsInTime.status == 0 && quitsInTime.installed == "new" && quitsInTime.reopened && !quitsInTime.reopenedWhileRunning)
let brokenCopy = swapTrial(copyLosesFile: true)
check("update swap: the copy made next to the app is the one checked (a broken copy isn't swapped in)",
      brokenCopy.status == 2 && brokenCopy.installed == "old" && !brokenCopy.freshLeft && brokenCopy.reopened
      && !brokenCopy.stagedLeft)
let lockedFolder = swapTrial(lockedApplications: true)
check("update: the swap waits at least as long as quitting may take to put lid settings back",
      Config.updateQuitWaitSeconds >= Config.quitSignalGraceSeconds)
check("update swap: if nothing can be written next to the installed app, nothing changes and it's reopened",
      lockedFolder.status == 2 && lockedFolder.installed == "old" && lockedFolder.reopened && !lockedFolder.stagedLeft)
let gaveUp = swapTrial(waitFor: fakeRunningApp(), tries: 1, maxWait: 1)
check("update swap: if the app never quits, it gives up without reopening anything",
      gaveUp.status == 4 && gaveUp.installed == "old" && !gaveUp.reopened)
do {
    // Only exit 5 alerts: every other ending reopens (or keeps) an app, and says so itself.
    let trials = [swapped, stuck, staleNew, stuckNew, firstMoveFails, secondMoveFails, backFails, previousStuck,
                  stale, impostor, wrongFolder, bareFolder, tampered, missing, late, quitsInTime, brokenCopy,
                  lockedFolder, gaveUp]
    check("update swap: only exit 5 shows the alert (every trial)",
          trials.allSatisfy { ($0.status == 5) == !$0.alerted.isEmpty } && trials.contains { $0.status == 5 })
}

// Only App/Updater.swift may go online (README's privacy promise).
let networkWords = ["URLSession", "URLRequest", "import Network", "CFNetwork", "socket(", "NSURLConnection",
                    "WebKit", "WKWebView", "releaseAPIURL", "releaseDownloadPrefix"]
let sourceFiles = (FileManager.default.enumerator(atPath: "Sources")?.allObjects as? [String] ?? [])
    .filter { $0.hasSuffix(".swift") }
let filesOnline = sourceFiles.filter { file in
    let text = (try? String(contentsOfFile: "Sources/\(file)", encoding: .utf8)) ?? ""
    // Config.swift defines the update addresses; it only may name them.
    let words = file == "Core/Config.swift" ? networkWords.filter { !$0.hasPrefix("release") } : networkWords
    return words.contains { text.contains($0) }
}
check("the source files were found (the two checks below read them)", !sourceFiles.isEmpty)
check("network code only in App/Updater.swift", filesOnline == ["App/Updater.swift"])
// Web addresses and download tools live only in Config.swift (so nothing else can load a
// page with Data(contentsOf:) or run curl without this check noticing).
let filesWithLinks = sourceFiles.filter { file in
    guard file != "Core/Config.swift" else { return false }
    let text = (try? String(contentsOfFile: "Sources/\(file)", encoding: .utf8)) ?? ""
    return ["http://", "https://", "curl", "/usr/bin/nc", "wget", "contentsOf: URL(string"].contains { text.contains($0) }
}
check("web addresses and download tools only in Config.swift", filesWithLinks.isEmpty)

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
