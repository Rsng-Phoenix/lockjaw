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
             detail: "Right-click the menu bar icon, or let it lock by itself after the wait you set in Settings. A small lock glows in the top-right corner while locked. Need a break? Pause Auto-Lock in the menu (5 minutes to until you resume). To keep the Mac awake for your agents, use Keep Awake in the menu or Settings → Keep Awake; for a closed lid, Settings → Lid & Heat."),
        Step(symbol: "touchid", title: "Unlock with Touch ID",
             detail: "Press the Touch ID button and keep your finger on it. Cancel or Esc closes the Touch ID window; Use Mac Password… lets you type your Mac password instead."),
        Step(symbol: "keyboard", title: "Or type your \(Config.appName) password",
             detail: "Anywhere, any time. Nothing shows while you type; the moment it's right, the Mac unlocks."),
        Step(symbol: "arrow.down.right.square", title: "Forgot it?",
             detail: "Click the very bottom-right corner of the screen: a panel opens for Touch ID or your Mac password."),
        Step(symbol: "checkmark.circle", title: "What still works while locked",
             detail: "Moving the pointer, brightness, volume, media keys, remote desktop and automation."),
        Step(symbol: "magnifyingglass", title: "If someone tries to open an app",
             detail: "Nothing opens. Optional: turn on Settings → Fake search, and Cmd+Space or the Spotlight icon opens a look-alike search (all your apps or only the ones you pick), while a click on the Dock or Stage Manager shows your message."),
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

/// "Check for Updates…": the only time Lockjaw goes online. Opening the window asks GitHub
/// for the latest release; Update Now downloads and checks it; Restart to Update swaps it in
/// after the owner approves quitting (password or Touch ID, like Quit).
final class UpdateModel: ObservableObject {
    enum Stage: Equatable {
        case checking
        case upToDate(latest: String)
        case available(ReleaseOffer)
        case downloading(version: String)
        case ready(version: String)
        case failed(String)
    }

    @Published var stage: Stage = .checking
    @Published var copied = false
    /// The checked app waiting to be swapped in (with Stage.ready).
    private(set) var stagedApp: URL?
    /// The version of the staged app.
    private var stagedVersion = ""
    /// Asks the owner to approve quitting, then swaps the staged app in (set by AppDelegate).
    var onRestartToUpdate: (URL, String) -> Void = { _, _ in }
    /// Whether Lockjaw is keeping the Mac awake now (the restart ends that; kept current by
    /// AppDelegate's refresh).
    @Published var keepingAwake = false
    /// Each check or download gets a number; an answer for an older one is ignored.
    private var attempt = 0

    var version: String { Updater.currentVersion }

    func check() {
        attempt += 1
        let current = attempt
        discardStaged()
        stage = .checking
        Updater.check { [weak self] result in
            guard let self, self.attempt == current else { return }
            switch result {
            case .upToDate(let latest): self.stage = .upToDate(latest: latest)
            case .available(let offer): self.stage = .available(offer)
            case .failed(let message): self.stage = .failed(message)
            }
        }
    }

    func download(_ offer: ReleaseOffer) {
        guard Updater.canReplaceApp else {
            stage = .failed("\(Config.appName) can't replace itself where it is now (this account can't change that folder). Move it to Applications, or use the command below.")
            return
        }
        attempt += 1
        let current = attempt
        stage = .downloading(version: offer.version)
        Updater.download(offer) { [weak self] result in
            guard let self, self.attempt == current else {
                // An answer nobody waits for any more: its download is not kept.
                if case .success(let app) = result { Updater.discard(app) }
                return
            }
            switch result {
            case .success(let app):
                self.stagedApp = app
                self.stagedVersion = offer.version
                self.stage = .ready(version: offer.version)
            case .failure(let failure):
                self.stage = .failed(failure.message)
            }
        }
    }

    func restartToUpdate() {
        guard let stagedApp else { return }
        onRestartToUpdate(stagedApp, stagedVersion)
    }

    /// The swap couldn't start: say so, keep the app as it is.
    func installFailed() {
        discardStaged()
        stage = .failed("The update couldn't start, so nothing was changed. Try again, or use the command below.")
    }

    /// Removes a downloaded update that won't be used (also when Lockjaw quits without it).
    func discardStaged() {
        Updater.discard(stagedApp)
        stagedApp = nil
        stagedVersion = ""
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
            stageView
            Text("\(Config.appName) goes online only when you open this window, and only to GitHub, to read the latest release and download it if you choose Update Now. Only \(Config.appName)'s version number is sent (GitHub sees your network address, as with any website).")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Divider()
            Text("Or update by hand: quit \(Config.appName) from its menu, then paste this in Terminal.")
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

    @ViewBuilder private var stageView: some View {
        switch model.stage {
        case .checking:
            busy("Checking GitHub for the latest version…")
        case .upToDate(let latest):
            Text(UpdateRules.isNewer(Updater.currentVersion, than: latest)
                 ? "This build is newer than the latest release (\(latest))."
                 : "You're up to date: \(latest) is the latest version.")
            Button("Check Again", action: model.check)
        case .available(let offer):
            Text("Version \(offer.version) is out.")
                .font(.headline)
            HStack {
                Button("Update Now") { model.download(offer) }
                    .keyboardShortcut(.defaultAction)
                Button("See What's New", action: model.openReleasePage)
            }
        case .downloading(let version):
            busy("Downloading \(version) and checking it…")
        case .ready(let version):
            Text("\(version) is downloaded and checked. \(Config.appName) will ask for your password if one is set (as for Quit), then quit, swap itself and open again; your settings and password stay.")
                .fixedSize(horizontal: false, vertical: true)
            if model.keepingAwake {
                Text("Keep Awake stops with the restart: start it again afterwards. (With the lid shut, the Mac sleeps once the new version has opened.)")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Restart to Update", action: model.restartToUpdate)
                .keyboardShortcut(.defaultAction)
        case .failed(let message):
            Text(message)
                .foregroundStyle(.red)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Try Again", action: model.check)
                Button("Open the Release Page", action: model.openReleasePage)
            }
        }
    }

    private func busy(_ text: String) -> some View {
        HStack(spacing: 8) {
            ProgressView().controlSize(.small)
            Text(text)
        }
    }
}
