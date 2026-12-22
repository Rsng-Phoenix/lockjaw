import Combine
import SwiftUI

/// State behind the Settings window.
final class SettingsModel: ObservableObject {
    @Published var passwordIsSet: Bool
    /// Read from macOS each time, so it matches System Settings → General → Login Items.
    @Published var opensAtLogin = LoginItem.isOn
    @Published var accessibilityOK = Permissions.accessibility
    @Published var inputMonitoringOK = Permissions.inputMonitoring
    @Published var isEditingPassword = false
    @Published var newPassword: [KeyToken] = []
    @Published var repeatPassword: [KeyToken] = []
    @Published var message = ""
    @Published var messageIsError = false
    /// Unit shown for the auto-lock wait (the value itself is stored in seconds).
    @Published var idleUnit = IdleTime.naturalUnit(for: AppSettings.shared.idleSeconds)
    /// What the "Lock after" box shows, as text; what is typed is saved on Return or when
    /// the box loses focus.
    @Published var amountText = ""
    /// Fake search: installed apps to pick from, the filter typed above them, and the box
    /// for adding a name that isn't installed.
    @Published var installedApps: [String] = []
    @Published var appFilter = ""
    @Published var newExtraName = ""

    /// The page shown (the sidebar's selection).
    @Published var page: SettingsPage = .general
    /// Lid & Heat status, refreshed with the permissions.
    @Published var lidRuleInstalled = LidKeeper.isRuleInstalled
    @Published var lidStatus = ""
    /// The while-locked display choice, kept (saved) while "Keep the Mac awake while locked"
    /// is off, so turning it back on brings the same choice back.
    var lastLockedAwakeMode: LockedAwakeMode {
        get {
            UserDefaults.standard.string(forKey: SettingsKeys.lockedAwakeModeWhenOn)
                .flatMap(LockedAwakeMode.init(rawValue:)).flatMap { $0 == .followMac ? nil : $0 }
                ?? Config.defaultLockedAwakeOnMode
        }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: SettingsKeys.lockedAwakeModeWhenOn) }
    }

    /// Called with the new record after a successful save.
    var onPasswordSaved: (PasswordRecord) -> Void = { _ in }
    var onCheckUpdates: () -> Void = {}
    var lidKeeper: LidKeeper?
    var onLockNow: () -> Void = {}
    var installedAppNames: () -> [String] = { [] }

    init(passwordIsSet: Bool) {
        self.passwordIsSet = passwordIsSet
    }

    func refreshPermissions() {
        accessibilityOK = Permissions.accessibility
        inputMonitoringOK = Permissions.inputMonitoring
        opensAtLogin = LoginItem.isOn
        installedApps = installedAppNames()
        lidRuleInstalled = LidKeeper.isRuleInstalled
        let heat = LidKeeper.heatLevel.logName
        let lid = LidKeeper.isLidClosed ? "closed" : "open"
        let settings = AppSettings.shared
        if lidKeeper?.restoreFailed == true {
            lidStatus = "Couldn't turn lid-close sleep back on (the system rule may be gone). Run this in Terminal: sudo \(PmsetCommand.disableSleep(false).sudoersLine)"
        } else if lidKeeper?.lowPowerRestoreFailed == true, let fix = lidKeeper?.lowPowerFixCommand {
            lidStatus = "Couldn't turn Low Power Mode back off (the system rule may be gone). Run this in Terminal: sudo \(fix)"
        } else if settings.lidAwakeOnCharger, !lidRuleInstalled {
            lidStatus = "Lid-closed mode is on, but its system rule is missing (removed, or \(Config.appName) was reinstalled), so it does nothing. Add it again below."
        } else if lidKeeper?.sleepDisabled == true {
            lidStatus = "Now: lid \(lid) · heat \(heat) · lid-close sleep is off (by \(Config.appName))"
        } else if LidKeeper.sleepIsOff {
            lidStatus = "Now: lid \(lid) · heat \(heat) · sleep is off by another app or setting, not \(Config.appName)"
        } else {
            lidStatus = "Now: lid \(lid) · heat \(heat) · lid-close sleep is on"
        }
    }

    // MARK: Lid & Heat (each risky switch asks first)

    /// Turning a "stay awake with the lid closed" switch on shows the warning (accept it to go
    /// on) and installs the system rule once; turning the last one off removes the rule.
    func setLidAwake(onBattery: Bool, _ on: Bool) {
        let settings = AppSettings.shared
        guard on else {
            // "Also on battery" only counts with the charger switch, so it goes off with it.
            if onBattery { settings.lidAwakeOnBattery = false } else {
                settings.lidAwakeOnCharger = false
                settings.lidAwakeOnBattery = false
            }
            if !settings.lidAwakeOnBattery, !settings.lidAwakeOnCharger,
               LidKeeper.isRuleInstalled || LidKeeper.legacyRuleExists {
                let removed = lidKeeper?.removeRule() ?? false
                show(removed ? "Lid-closed mode is off and its system rule is removed."
                             : "Lid-closed mode is off. The system rule wasn't removed (admin password cancelled); use Remove System Rule below to try again.",
                     error: !removed)
            }
            lidRuleInstalled = LidKeeper.isRuleInstalled
            return
        }
        guard confirmLidWarning(onBattery: onBattery) else { return }
        guard addRuleIfMissing() else { return }
        if onBattery { settings.lidAwakeOnBattery = true } else { settings.lidAwakeOnCharger = true }
        lidRuleInstalled = LidKeeper.isRuleInstalled
        show("On. Closing the lid won't sleep the Mac while \(Config.appName) is keeping it awake.", error: false)
    }

    /// Adds the system rule if it isn't there (macOS asks for the admin password).
    @discardableResult
    func addRuleIfMissing() -> Bool {
        defer { refreshPermissions() }
        guard !LidKeeper.isRuleInstalled else { return true }
        guard LidKeeper.installRule() else {
            show("Not done: the admin password is needed once to add the system rule.", error: true)
            return false
        }
        lidKeeper?.ruleChanged()
        show("The system rule is added.", error: false)
        return true
    }

    /// Removes the system rule (when both lid switches are off, or to tidy up).
    func removeRule() {
        let removed = lidKeeper?.removeRule() ?? false
        show(removed ? "The system rule is removed." : "Not removed (admin password cancelled).", error: !removed)
        refreshPermissions()
    }

    func setHeatSleep(_ on: Bool) {
        guard !on else {
            AppSettings.shared.heatSleep = true
            return
        }
        let alert = NSAlert()
        alert.alertStyle = .critical
        alert.messageText = "Keep running even when the Mac gets hot?"
        alert.informativeText = "\(Config.appName) will no longer put a hot Mac with the lid closed to sleep. macOS still shuts it down by itself at dangerous heat, but running hot for long can wear the battery. Only do this with good airflow, never in a bag."
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "I accept the risk"
        alert.addButton(withTitle: "Turn Off Protection")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard Dialog.run(alert) == .alertFirstButtonReturn else { return }
        guard alert.suppressionButton?.state == .on else {
            show("Protection kept: tick \"I accept the risk\" to turn it off.", error: true)
            return
        }
        AppSettings.shared.heatSleep = false
        log.notice("heat.sleep off accepted=true")
    }

    private func confirmLidWarning(onBattery: Bool) -> Bool {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = onBattery ? "Stay awake with the lid closed, on battery too?"
                                      : "Stay awake with the lid closed, on the charger?"
        var text = "While \(Config.appName) is keeping your Mac awake (Keep Awake, or \"Keep the Mac awake while locked\"), closing the lid won't put it to sleep, so your agents and jobs keep running. Sleep is fully off then, also when idle.\n\n"
            + "• A closed Mac cools less well. Keep it on a hard surface, never in a bag or sleeve.\n"
            + "• \(Config.appName) slows it down and then puts it to sleep if it gets too hot (Lid & Heat switches).\n"
        if onBattery {
            text += "• On battery it drains the battery; it always stops below your low-battery level (\(AppSettings.shared.keepAwakeLowBatteryPercent)%).\n"
        }
        text += "• macOS keeps this setting through a restart. If the Mac crashes or is forced off meanwhile, sleep stays off until \(Config.appName) opens again (turn on \"Open \(Config.appName) when I log in\"), or run: sudo pmset -a disablesleep 0\n"
        text += "• The first time, macOS asks for your admin password: \(Config.appName) adds one small system rule that only allows switching sleep and Low Power Mode (any app you run could use those few commands too). Turning lid-closed mode off removes it.\n\n"
            + "You can skip this: your Mac then sleeps when the lid closes, as usual."
        alert.informativeText = text
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = "I understand the risks"
        alert.addButton(withTitle: "Turn On")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        guard Dialog.run(alert) == .alertFirstButtonReturn else { return false }
        guard alert.suppressionButton?.state == .on else {
            show("Not turned on: tick \"I understand the risks\" first.", error: true)
            return false
        }
        log.notice("lid.warning accepted battery=\(onBattery, privacy: .public)")
        return true
    }

    /// Installed apps matching the filter, A to Z.
    var filteredApps: [String] {
        let filter = appFilter.trimmingCharacters(in: .whitespaces)
        return filter.isEmpty ? installedApps
            : installedApps.filter { $0.localizedCaseInsensitiveContains(filter) }
    }

    func beginPasswordChange() {
        let reason = (passwordIsSet ? "reset your " : "set your ") + "\(Config.appName) password"
        OwnerCheck.confirm(reason: reason, for: .settings) { [weak self] ok in
            guard let self else { return }
            if ok {
                self.newPassword = []
                self.repeatPassword = []
                self.show("", error: false)
                self.isEditingPassword = true
            } else {
                self.show("Not changed: your Mac password or Touch ID is needed first.", error: true)
            }
        }
    }

    func cancelPasswordChange() {
        newPassword = []
        repeatPassword = []
        isEditingPassword = false
        show("", error: false)
    }

    func savePassword() {
        guard newPassword.count >= Config.minimumPasswordLength else {
            show("Use at least \(Config.minimumPasswordLength) keys.", error: true)
            return
        }
        guard newPassword == repeatPassword else {
            show("The two passwords are not the same. Type them again.", error: true)
            repeatPassword = []
            return
        }
        do {
            let record = try PasswordHasher.makeRecord(for: newPassword)
            try PasswordStore.save(record)
            newPassword = []
            repeatPassword = []
            isEditingPassword = false
            passwordIsSet = true
            onPasswordSaved(record)
            show("Password saved. Only its scrambled hash is stored, in a file only your account can read.", error: false)
        } catch {
            show("Could not save the password. Check that your Library folder can be written to.", error: true)
        }
    }

    func setOpensAtLogin(_ on: Bool) {
        opensAtLogin = LoginItem.set(on)
        guard on, !opensAtLogin else { return }
        if LoginItem.needsApproval {
            show("Allow \(Config.appName) in the Login Items window that opened.", error: true)
            LoginItem.openApprovalSettings()
        } else {
            show("macOS did not add \(Config.appName) to Login Items. Try again, or add it in System Settings → General → Login Items.", error: true)
        }
    }

    private func show(_ text: String, error: Bool) {
        message = text
        messageIsError = error
    }
}


/// The Settings sidebar: one short page per topic, so every setting is easy to find.
enum SettingsPage: String, CaseIterable, Identifiable {
    case general, unlock, keepAwake, lidHeat, privacy, look, permissions, updates
    var id: String { rawValue }

    var title: String {
        switch self {
        case .general: return "General"
        case .unlock: return "Unlock"
        case .keepAwake: return "Keep Awake"
        case .lidHeat: return "Lid & Heat"
        case .privacy: return "Privacy"
        case .look: return "Look"
        case .permissions: return "Permissions"
        case .updates: return "Updates"
        }
    }

    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .unlock: return "key"
        case .keepAwake: return "sun.max"
        case .lidHeat: return "laptopcomputer"
        case .privacy: return "eye.slash"
        case .look: return "paintbrush"
        case .permissions: return "checkmark.shield"
        case .updates: return "arrow.down.circle"
        }
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var model: SettingsModel
    @FocusState private var amountFocused: Bool
    private var windowHeight: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? Config.settingsWindowMaxHeight
        return min(Config.settingsWindowMaxHeight, screen - Config.settingsWindowScreenMargin)
    }

    private let refresh = Timer.publish(every: Config.settingsRefreshSeconds, on: .main, in: .common).autoconnect()

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 0) {
                page
                if !model.message.isEmpty {
                    Divider()
                    Text(model.message)
                        .font(.callout)
                        .foregroundStyle(model.messageIsError ? Color.red : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, Config.settingsMessagePadding.width)
                        .padding(.vertical, Config.settingsMessagePadding.height)
                }
            }
        }
        // A fixed height makes each page scroll; without it the window grows past the screen.
        .frame(width: Config.settingsWindowWidth, height: windowHeight)
        .onReceive(refresh) { _ in model.refreshPermissions() }
        .onAppear(perform: showAmount)
        .onChange(of: settings.idleSeconds) { _, _ in showAmount() }
        .onChange(of: model.page) { _, _ in model.message = "" }   // a message belongs to its page
        .onChange(of: amountFocused) { _, focused in if !focused { commitAmount() } }
        .onChange(of: model.idleUnit) { _, newUnit in
            // Switching to minutes rounds to whole minutes, so the box never shows 0.
            if newUnit == .minutes {
                let minutes = max(1, Int((Double(settings.idleSeconds) / 60).rounded()))
                settings.idleSeconds = IdleTime.clamp(minutes * 60)
            }
            showAmount()
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            List(SettingsPage.allCases, selection: Binding(get: { model.page },
                                                           set: { if let page = $0 { model.page = page } })) { page in
                Label(page.title, systemImage: page.symbol).tag(page)
            }
            .listStyle(.sidebar)
            Divider()
            Signature()
                .padding(.vertical, Config.settingsMessagePadding.height)
        }
        .frame(width: Config.settingsSidebarWidth)
    }

    @ViewBuilder private var page: some View {
        switch model.page {
        case .general: generalPage
        case .unlock: unlockPage
        case .keepAwake: keepAwakePage
        case .lidHeat: lidHeatPage
        case .privacy: privacyPage
        case .look: lookPage
        case .permissions: permissionsPage
        case .updates: updatesPage
        }
    }

    private func note(_ text: String) -> some View {
        Text(text).font(.callout).foregroundStyle(.secondary)
    }

    // MARK: Pages

    private var generalPage: some View {
        Form {
            Section {
                AppHeader(subtitle: "Locks the keyboard and trackpad clicks while your Mac and your agents keep working.")
            }
            Section("Auto-lock") {
                Toggle("Lock by itself when I'm away", isOn: $settings.autoLock)
                HStack {
                    Text("Lock after")
                    TextField("", text: $model.amountText)
                        .focused($amountFocused)
                        .onSubmit(commitAmount)
                        .frame(width: 56)
                        .multilineTextAlignment(.trailing)
                    Picker("", selection: $model.idleUnit) {
                        Text("seconds").tag(IdleTime.Unit.seconds)
                        Text("minutes").tag(IdleTime.Unit.minutes)
                    }
                    .labelsHidden()
                    .frame(width: 110)
                }
                .disabled(!settings.autoLock)
                note("without real keyboard or trackpad use (\(IdleTime.describe(Config.idleSecondsRange.lowerBound)) to \(IdleTime.describe(Config.idleSecondsRange.upperBound))). Agents and remote desktop do not count as use.")
                Toggle("Mouse movement counts as use", isOn: $settings.mouseMovementCounts)
                    .disabled(!settings.autoLock)
            }
            Section("Start") {
                Toggle("Open \(Config.appName) when I log in", isOn: Binding(
                    get: { model.opensAtLogin },
                    set: { model.setOpensAtLogin($0) }))
                Button("Lock now") { model.onLockNow() }
                    .disabled(!model.passwordIsSet || !model.accessibilityOK)
            }
            Section("Good to know") {
                note("While locked: mouse movement, brightness, volume and play/next/previous still work. Remote desktop and agents are not blocked. The power button and Touch ID can't be blocked by any app. Right-click the menu bar icon to lock at once. \(Config.appName) is not a replacement for your Mac's own lock screen.")
            }
        }
        .formStyle(.grouped)
    }

    private var unlockPage: some View {
        Form {
            Section("\(Config.appName) password") {
                if model.isEditingPassword {
                    KeyCaptureField(tokens: $model.newPassword,
                                    placeholder: "New password (at least \(Config.minimumPasswordLength) keys)")
                    KeyCaptureField(tokens: $model.repeatPassword, placeholder: "Type it again",
                                    onSubmit: { model.savePassword() })
                    HStack {
                        Button("Cancel") { model.cancelPasswordChange() }
                        Spacer()
                        Button("Save password") { model.savePassword() }
                            .keyboardShortcut(.defaultAction)
                    }
                } else {
                    LabeledContent("Status", value: model.passwordIsSet ? "Set" : "Not set yet")
                    Button(model.passwordIsSet ? "Reset password…" : "Set password…") {
                        model.beginPasswordChange()
                    }
                }
                note("Changing this password always asks for your Mac password or Touch ID first.")
            }
            Section("Ways to unlock") {
                note("• Type this password anywhere while locked: nothing shows until it unlocks.\n• Press the Touch ID button and keep your finger on it.\n• Click the invisible spot in the bottom-right corner for Touch ID or your Mac password.")
            }
        }
        .formStyle(.grouped)
    }

    private var keepAwakePage: some View {
        Form {
            Section("While locked") {
                Toggle("Keep the Mac awake while locked", isOn: Binding(
                    get: { settings.lockedAwakeMode != .followMac },
                    set: { on in
                        if on {
                            settings.lockedAwakeMode = model.lastLockedAwakeMode
                        } else {
                            model.lastLockedAwakeMode = settings.lockedAwakeMode
                            settings.lockedAwakeMode = .followMac
                        }
                    }))
                Toggle("Let the display turn off while locked", isOn: Binding(
                    // While the main switch is off, it shows the choice that will come back.
                    get: { (settings.lockedAwakeMode == .followMac ? model.lastLockedAwakeMode : settings.lockedAwakeMode) == .macOnly },
                    set: { settings.lockedAwakeMode = $0 ? .macOnly : .displayOn }))
                    .disabled(settings.lockedAwakeMode == .followMac)
                note("Off: the Mac follows its own sleep settings, and running jobs stop if it sleeps.")
            }
            Section("Keep Awake from the menu") {
                Toggle("Let the display turn off during Keep Awake", isOn: $settings.keepAwakeAllowDisplaySleep)
                note("Menu bar icon → Keep Awake: for minutes or hours, until a time, while an app runs, or while a file downloads.")
            }
            if PowerKeeper.battery() != nil {
                Section("Battery") {
                    Toggle("Stop keeping awake when the battery is low", isOn: $settings.keepAwakeStopOnLowBattery)
                    Picker("Low means below", selection: $settings.keepAwakeLowBatteryPercent) {
                        ForEach(Config.keepAwakeLowBatteryChoices, id: \.self) { Text("\($0)%").tag($0) }
                    }
                    // (Lid-closed mode always uses this level, so it stays settable for it.)
                    .disabled(!settings.keepAwakeStopOnLowBattery && !settings.lidAwakeOnCharger)
                    note("On battery below that level, Keep Awake ends and the while-locked switch waits until the Mac is on power. Lid-closed mode always stops there.")
                }
            }
        }
        .formStyle(.grouped)
    }

    private var lidHeatPage: some View {
        Form {
            Section("Lid closed") {
                if !LidKeeper.hasLid {
                    note("This Mac has no lid, so there's nothing to set here.")
                }
                Toggle("Stay awake with the lid closed, on the charger", isOn: Binding(
                    get: { settings.lidAwakeOnCharger }, set: { model.setLidAwake(onBattery: false, $0) }))
                Toggle("Also on battery", isOn: Binding(
                    get: { settings.lidAwakeOnBattery }, set: { model.setLidAwake(onBattery: true, $0) }))
                    .disabled(!settings.lidAwakeOnCharger)
                Toggle("Turn the screen fully dark when the lid closes", isOn: $settings.lidDimScreen)
                    .disabled(!settings.lidAwakeOnCharger)
                note("Works while \(Config.appName) keeps the Mac awake: a Keep Awake session, or locked with \"Keep the Mac awake while locked\" on. The two stay-awake switches show a warning first; the first one asks for your admin password once. On battery it always stops below the low-battery level (Keep Awake page).")
            }
            .disabled(!LidKeeper.hasLid)
            Section("Heat") {
                Toggle("Slow down when hot (Low Power Mode)", isOn: $settings.heatSlowDown)
                Toggle("Sleep if it stays hot", isOn: Binding(
                    get: { settings.heatSleep }, set: { model.setHeatSleep($0) }))
                note("With the lid closed and the Mac getting hot, \(Config.appName) first turns on Low Power Mode, then puts it to sleep if it is still hot after \(IdleTime.describe(Int(Config.heatSlowDownSeconds))) (with Slow down off, as soon as it's hot). macOS itself always shuts down a Mac at dangerous heat.")
            }
            Section("Status") {
                LabeledContent("System rule", value: model.lidRuleInstalled ? "Installed" : "Not installed")
                note(model.lidStatus)
                if settings.lidAwakeOnCharger, !model.lidRuleInstalled {
                    Button("Add System Rule…") { model.addRuleIfMissing() }
                } else if !settings.lidAwakeOnCharger, model.lidRuleInstalled || LidKeeper.legacyRuleExists {
                    Button("Remove System Rule…") { model.removeRule() }
                }
            }
        }
        .formStyle(.grouped)
    }

    private var privacyPage: some View {
        Form {
            Section("Privacy cover") {
                Toggle("Cover the screen while locked", isOn: $settings.coverWhileLocked)
                Toggle("Use black instead of blur", isOn: $settings.coverBlack)
                    .disabled(!settings.coverWhileLocked)
                Picker("Then turn the screen fully off after", selection: $settings.blackoutDelaySeconds) {
                    ForEach(Config.blackoutDelayChoices, id: \.self) { Text($0 == 0 ? "Never" : IdleTime.describe($0)).tag($0) }
                }
                .disabled(!settings.coverWhileLocked || !settings.coverBlack)
                note("With the black cover, the built-in screen goes fully dark (not even the pointer shows) when nobody touches the keyboard or trackpad for that long. Touch either to see the cover again (pointer moves need Input Monitoring). An external display keeps the black cover.")
                note("Hides what's on screen while your agents keep running underneath. Unlocking removes it. The Mac stays signed in, so this is not a replacement for your Mac's own lock screen; check your company's rules.")
            }
            Section("Fake search") {
                Toggle("Fake search while locked", isOn: $settings.surpriseEnabled)
                Group {
                    TextField("Text they see", text: $settings.surpriseText,
                              prompt: Text(Config.defaultSurpriseText))
                    Toggle("Only show the apps I pick", isOn: $settings.surpriseOnlyChosen)
                    if settings.surpriseOnlyChosen {
                        DisclosureGroup("Pick apps (\(pickedInstalledCount) picked)") {
                            TextField("Search your apps", text: $model.appFilter)
                            ForEach(model.filteredApps, id: \.self) { name in
                                Toggle(name, isOn: chosenBinding(name))
                            }
                        }
                    }
                    ForEach(settings.surpriseExtraNames, id: \.self) { name in
                        HStack {
                            Text(name)
                            Spacer()
                            Button("Remove") { settings.surpriseExtraNames.removeAll { $0 == name } }
                        }
                    }
                    HStack {
                        TextField("Add a name that isn't installed", text: $model.newExtraName)
                            .onSubmit(addExtraName)
                        Button("Add", action: addExtraName)
                            .disabled(model.newExtraName.trimmingCharacters(in: .whitespaces).isEmpty
                                      || settings.surpriseExtraNames.count >= Config.surpriseExtraNamesLimit)
                    }
                }
                .disabled(!settings.surpriseEnabled)
                note("While locked, Cmd+Space or the Spotlight icon opens a look-alike search; whatever they pick, no app opens and they see your text. Off: \(Config.appName) doesn't even look at which apps you have.")
            }
        }
        .formStyle(.grouped)
    }

    private var lookPage: some View {
        Form {
            Section("While locked") {
                Toggle("Show a glowing lock in the top-right corner", isOn: $settings.showCornerLock)
                Toggle("Show a small lock when someone clicks", isOn: $settings.showClickSign)
            }
        }
        .formStyle(.grouped)
    }

    private var permissionsPage: some View {
        Form {
            Section("macOS permissions") {
                permissionRow("Accessibility", detail: "blocks keys and clicks",
                              ok: model.accessibilityOK,
                              open: Permissions.openAccessibilitySettings)
                permissionRow("Input Monitoring", detail: "notices when you are away",
                              ok: model.inputMonitoringOK,
                              open: Permissions.openInputMonitoringSettings)
            }
        }
        .formStyle(.grouped)
    }

    private var updatesPage: some View {
        Form {
            Section("Updates") {
                LabeledContent("Version", value: Updater.currentVersion)
                Button("Check for Updates…") { model.onCheckUpdates() }
                note("\(Config.appName) goes online only when you check, and only to GitHub.")
            }
        }
        .formStyle(.grouped)
    }

    // MARK: Helpers

    /// Picked apps that are still installed (an uninstalled pick is kept but not counted).
    private var pickedInstalledCount: Int {
        settings.surpriseChosenApps.filter(model.installedApps.contains).count
    }

    /// One app's checkbox in "Pick apps".
    private func chosenBinding(_ name: String) -> Binding<Bool> {
        Binding(get: { settings.surpriseChosenApps.contains(name) },
                set: { on in
                    settings.surpriseChosenApps.removeAll { $0 == name }
                    if on { settings.surpriseChosenApps.append(name) }
                })
    }

    private func addExtraName() {
        let name = String(model.newExtraName.trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(Config.surpriseExtraNameMaxLength))
        guard !name.isEmpty, settings.surpriseExtraNames.count < Config.surpriseExtraNamesLimit,
              !settings.surpriseExtraNames.contains(where: { $0.caseInsensitiveCompare(name) == .orderedSame })
        else { return }
        settings.surpriseExtraNames.append(name)
        model.newExtraName = ""
    }

    private func showAmount() {
        model.amountText = String(amount.wrappedValue)
    }

    /// Saves what was typed (digits only, kept within the allowed range); anything else
    /// puts the saved value back in the box.
    private func commitAmount() {
        let text = model.amountText.trimmingCharacters(in: .whitespaces)
        if let typed = Int(text), typed > 0 {
            amount.wrappedValue = typed
        }
        showAmount()
    }

    /// The number in the box, in the chosen unit; stored as seconds.
    private var amount: Binding<Int> {
        Binding(get: { settings.idleSeconds / model.idleUnit.seconds },
                set: { settings.idleSeconds = IdleTime.seconds(amount: $0, unit: model.idleUnit) })
    }

    private func permissionRow(_ name: String, detail: String, ok: Bool,
                               open: @escaping () -> Void) -> some View {
        HStack {
            Image(systemName: ok ? "checkmark.circle.fill" : "exclamationmark.circle.fill")
                .foregroundStyle(ok ? Color.green : Color.orange)
            VStack(alignment: .leading) {
                Text(name)
                Text(detail).font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            if !ok { Button("Open settings", action: open) }
        }
    }
}
