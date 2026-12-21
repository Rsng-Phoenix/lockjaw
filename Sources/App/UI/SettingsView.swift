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

    /// Called with the new record after a successful save.
    var onPasswordSaved: (PasswordRecord) -> Void = { _ in }
    var onLockNow: () -> Void = {}

    init(passwordIsSet: Bool) {
        self.passwordIsSet = passwordIsSet
    }

    func refreshPermissions() {
        accessibilityOK = Permissions.accessibility
        inputMonitoringOK = Permissions.inputMonitoring
        opensAtLogin = LoginItem.isOn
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
        // The settings scroll above; the credit sits in its own footer below them, so the
        // two never overlap.
        VStack(spacing: 0) {
            settingsForm
            Divider()
            Signature()
                .padding(.vertical, 10)
        }
        // A fixed height makes the form scroll; without it the window grows past the screen.
        .frame(width: Config.settingsWindowWidth, height: windowHeight)
        .onReceive(refresh) { _ in model.refreshPermissions() }
        .onAppear(perform: showAmount)
        .onChange(of: settings.idleSeconds) { _, _ in showAmount() }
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

    private var settingsForm: some View {
        Form {
            Section {
                AppHeader(subtitle: "Locks the keyboard and trackpad clicks while your Mac keeps working.")
            }
            Section("Lock") {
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
                Text("without real keyboard or trackpad use (\(IdleTime.describe(Config.idleSecondsRange.lowerBound)) to \(IdleTime.describe(Config.idleSecondsRange.upperBound))). Agents and remote desktop do not count as use.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Toggle("Mouse movement counts as use", isOn: $settings.mouseMovementCounts)
                    .disabled(!settings.autoLock)
                Toggle("Show a small lock when someone clicks while locked",
                       isOn: $settings.showClickSign)
                Toggle("Show a glowing lock in the top-right corner while locked",
                       isOn: $settings.showCornerLock)
                Toggle("Open \(Config.appName) when I log in", isOn: Binding(
                    get: { model.opensAtLogin },
                    set: { model.setOpensAtLogin($0) }))
                Button("Lock now") { model.onLockNow() }
                    .disabled(!model.passwordIsSet || !model.accessibilityOK)
            }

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
                if !model.message.isEmpty {
                    Text(model.message)
                        .font(.callout)
                        .foregroundStyle(model.messageIsError ? Color.red : Color.secondary)
                }
                Text("To unlock: type this password anywhere while locked (nothing shows until it unlocks), or click the invisible spot in the bottom-right corner of the screen for Touch ID or your Mac password. Changing this password always asks for your Mac password or Touch ID first.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Surprise") {
                Toggle("Fake search while locked", isOn: $settings.surpriseEnabled)
                TextField("Text they see", text: $settings.surpriseText,
                          prompt: Text(Config.defaultSurpriseText))
                    .disabled(!settings.surpriseEnabled)
                Text("While locked, Cmd+Space or the Spotlight icon in the menu bar opens a look-alike search with your apps. Whatever they pick, no app opens: they see this text on a lock card. A click on the Dock or Stage Manager shows it too.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            Section("Permissions") {
                permissionRow("Accessibility", detail: "blocks keys and clicks",
                              ok: model.accessibilityOK,
                              open: Permissions.openAccessibilitySettings)
                permissionRow("Input Monitoring", detail: "notices when you are away",
                              ok: model.inputMonitoringOK,
                              open: Permissions.openInputMonitoringSettings)
            }

            Section("Good to know") {
                Text("While locked: mouse movement, brightness, volume and play/next/previous still work. Remote desktop and agents are not blocked. The power button, closing the lid and Touch ID cannot be blocked by any app. Right-click the menu bar icon to lock at once.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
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
