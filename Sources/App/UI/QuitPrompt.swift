import AppKit
import Combine
import SwiftUI

/// State behind the "Quit Lockjaw" window: quitting needs the app's password,
/// or Touch ID / the Mac password, so nobody else can switch the lock off.
final class QuitModel: ObservableObject {
    @Published var tokens: [KeyToken] = []
    @Published var message = ""
    @Published var isChecking = false

    var record: () -> PasswordRecord? = { nil }
    var onApproved: () -> Void = {}
    var onCancel: () -> Void = {}

    /// Clears the box for a new try. A pause after a wrong password keeps running, so
    /// closing and reopening the window doesn't skip it.
    func reset() {
        tokens = []
        message = ""
    }

    func submit() {
        guard !isChecking, let record = record() else { return }
        guard PasswordHasher.matches(tokens, record: record) else {
            tokens = []
            message = "Wrong password."
            // A short pause after each wrong try slows down guessing.
            isChecking = true
            DispatchQueue.main.asyncAfter(deadline: .now() + Config.quitWrongPasswordPause) {
                [weak self] in self?.isChecking = false
            }
            log.notice("quit.wrong-password")
            return
        }
        approve(method: "app-password")
    }

    func useOwnerCheck() {
        OwnerCheck.confirm(reason: "quit \(Config.appName)", for: .quit) { [weak self] ok in
            if ok {
                self?.approve(method: "owner-check")
            } else {
                self?.message = "Not quit: Touch ID or your Mac password is needed."
            }
        }
    }

    private func approve(method: String) {
        tokens = []
        log.notice("quit.approved method=\(method, privacy: .public)")
        onApproved()
    }
}

struct QuitView: View {
    @ObservedObject var model: QuitModel

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AppHeader(subtitle: "Quitting switches the lock off.")
            Text("Type your \(Config.appName) password to quit.")
                .font(.headline)
            KeyCaptureField(tokens: $model.tokens, placeholder: "\(Config.appName) password",
                            onSubmit: { model.submit() })
            if !model.message.isEmpty {
                Text(model.message).font(.callout).foregroundStyle(Color.red)
            }
            HStack {
                Button("Use Touch ID or Mac password…") { model.useOwnerCheck() }
                Spacer()
                Button("Cancel") { model.onCancel() }
                    .keyboardShortcut(.cancelAction)
                Button("Quit") { model.submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.tokens.isEmpty || model.isChecking)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
