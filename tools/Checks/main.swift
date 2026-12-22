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
check("build.sh copies the in-app marks the app looks for",
      builder.contains("\(Config.markResourceDark).png") && builder.contains("\(Config.markResourceLight).png"))
check("install.sh downloads the zip build.sh makes",
      installerValue("ZIP_NAME") == "\(Config.appName)-macOS.zip")

check("update links point at the installer's repository",
      installerValue("REPO").map { Config.installCommand.contains($0) && Config.latestReleaseURL.contains($0) } == true)

print("\(passed) passed, \(failures) failed")
exit(failures == 0 ? 0 : 1)
