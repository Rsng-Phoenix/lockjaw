import AppKit
import SwiftUI

/// "How to use Lockjaw": the few things anyone needs to know, one step per row. Opens by
/// itself on first start, and any time from the menu.
struct HowToView: View {
    private struct Step: Identifiable {
        let symbol: String
        let title: String
        let detail: String
        var id: String { title }
    }

    private let steps: [Step] = [
        Step(symbol: "lock.fill", title: "Lock",
             detail: "Right-click the menu bar icon, or let it lock by itself after the wait you set in Settings. A small lock glows in the top-right corner while locked. Need a break? Pause Auto-Lock in the menu (5 minutes to until you resume)."),
        Step(symbol: "touchid", title: "Unlock with Touch ID",
             detail: "Press the Touch ID button and keep your finger on it. Cancel or Esc closes the Touch ID window; Use Mac Password… lets you type your Mac password instead."),
        Step(symbol: "keyboard", title: "Or type your \(Config.appName) password",
             detail: "Anywhere, any time. Nothing shows while you type; the moment it's right, the Mac unlocks."),
        Step(symbol: "arrow.down.right.square", title: "Forgot it?",
             detail: "Click the very bottom-right corner of the screen: a panel opens for Touch ID or your Mac password."),
        Step(symbol: "checkmark.circle", title: "What still works while locked",
             detail: "Moving the pointer, brightness, volume, media keys, remote desktop and automation."),
        Step(symbol: "magnifyingglass", title: "If someone tries to open an app",
             detail: "Cmd+Space or the Spotlight icon opens a fake search; a click on the Dock or Stage Manager shows your message. Nothing opens. Choose its apps, or turn it off, in Settings → Fake search."),
        Step(symbol: "power", title: "Quitting",
             detail: "Quit \(Config.appName)… in the menu asks for your \(Config.appName) password, Touch ID or Mac password."),
    ]

    var onClose: () -> Void = {}

    /// Fits a short screen; the steps scroll inside.
    private var height: CGFloat {
        let screen = NSScreen.main?.visibleFrame.height ?? Config.howToWindowHeight
        return min(Config.howToWindowHeight, screen - Config.settingsWindowScreenMargin)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AppHeader(subtitle: "How to use it")
                .padding(20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(steps) { step in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: step.symbol)
                                .font(.system(size: 20, weight: .medium))
                                .foregroundStyle(.tint)
                                .frame(width: 28)
                            VStack(alignment: .leading, spacing: 3) {
                                Text(step.title).font(.headline)
                                Text(step.detail)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(20)
            }
            Divider()
            HStack {
                Spacer()
                Button("Got it", action: onClose)
                    .keyboardShortcut(.defaultAction)
            }
            .padding(14)
        }
        .frame(width: Config.infoWindowWidth, height: height)
    }
}

/// "Check for Updates…": shows the version and opens the latest release page in the
/// browser. Lockjaw itself never connects to the internet; the install command also updates.
final class UpdateModel: ObservableObject {
    @Published var copied = false

    var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    func openReleasePage() {
        guard let url = URL(string: Config.latestReleaseURL) else { return }
        NSWorkspace.shared.open(url)
    }

    func copyInstallCommand() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(Config.installCommand, forType: .string)
        copied = true
    }
}

struct UpdateView: View {
    @ObservedObject var model: UpdateModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            AppHeader(subtitle: "You have version \(model.version)")
            Text("See what's new and whether a newer version is out on the release page. \(Config.appName) itself never connects to the internet: the page opens in your browser.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button("Open the latest release", action: model.openReleasePage)
                .keyboardShortcut(.defaultAction)
            Divider()
            Text("To update: quit \(Config.appName) from its menu, then paste this in Terminal.")
                .font(.callout)
            Text(Config.installCommand)
                .font(.system(.caption, design: .monospaced))
                .textSelection(.enabled)
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            Button(model.copied ? "Copied" : "Copy the command", action: model.copyInstallCommand)
        }
        .padding(20)
        .frame(width: Config.infoWindowWidth)
    }
}
