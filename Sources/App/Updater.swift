import AppKit
import CryptoKit

/// The only code in Lockjaw that goes online, and only when the owner opens Check for
/// Updates. It asks GitHub for the latest release; on Update Now it downloads that release's
/// zip, checks it against GitHub's SHA-256 and the app's own signature, and keeps it ready.
/// The swap itself happens after Lockjaw quits (see installOnQuit).
enum Updater {
    enum CheckResult {
        case upToDate(latest: String)
        case available(ReleaseOffer)
        case failed(String)
    }

    /// Follows a redirect only to GitHub's own hosts (release files come from its download
    /// servers); anything else is refused, so Lockjaw never talks to another site.
    private final class RedirectGuard: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
            let allowed = UpdateRules.isAllowedRedirect(request.url)
            if !allowed { log.error("update.redirect refused host=\(request.url?.host ?? "", privacy: .public)") }
            completionHandler(allowed ? request : nil)
        }
    }

    /// No cache, no cookies, nothing stored: each check is a fresh, anonymous request.
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieAcceptPolicy = .never
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.timeoutIntervalForRequest = Config.updateRequestTimeout
        config.timeoutIntervalForResource = Config.updateDownloadTimeout
        // Accept-Language is set to plain English, so the Mac's language and region aren't sent.
        config.httpAdditionalHeaders = [
            "User-Agent": "\(Config.appName)/\(currentVersion)",
            "Accept": "application/vnd.github+json",
            "Accept-Language": "en",
        ]
        return URLSession(configuration: config, delegate: RedirectGuard(), delegateQueue: nil)
    }()

    static var currentVersion: String {
        // "?" isn't a version, so a missing one never makes every release look newer.
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
    }

    /// Lockjaw can swap itself only where this account may replace it (normally Applications).
    static var canReplaceApp: Bool {
        let app = Bundle.main.bundleURL
        return FileManager.default.isWritableFile(atPath: app.deletingLastPathComponent().path)
            && FileManager.default.isWritableFile(atPath: app.path)
    }

    // MARK: Check

    /// Asks GitHub for the latest release. Answers on the main thread.
    static func check(completion: @escaping (CheckResult) -> Void) {
        guard let url = URL(string: Config.releaseAPIURL) else {
            completion(.failed("The update address is not valid."))
            return
        }
        log.notice("update.check started")
        session.dataTask(with: url) { data, response, error in
            let result = checkResult(data: data, response: response, error: error)
            switch result {
            case .upToDate(let latest):
                log.notice("update.check result=up-to-date latest=\(latest, privacy: .public)")
            case .available(let offer):
                log.notice("update.check result=available latest=\(offer.version, privacy: .public)")
            case .failed(let message):
                log.error("update.check result=failed reason=\(message, privacy: .public)")
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    /// GitHub sent Lockjaw to a host outside Config's list (it doesn't follow those).
    private static let redirectRefused = "GitHub sent the request somewhere \(Config.appName) doesn't go, so it stopped. Use the release page."

    private static func checkResult(data: Data?, response: URLResponse?, error: Error?) -> CheckResult {
        if let error {
            return .failed("Couldn't reach GitHub: \(error.localizedDescription)")
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        // (A redirect Lockjaw refused ends here as a 3xx: trying again won't help.)
        if (300..<400).contains(status) { return .failed(redirectRefused) }
        guard status == 200, let data else {
            return .failed("GitHub didn't answer as expected (code \(status)). Try again later.")
        }
        guard let release = try? JSONDecoder().decode(LatestRelease.self, from: data) else {
            return .failed("GitHub's answer couldn't be read.")
        }
        guard UpdateRules.versionParts(release.tag) != nil else {
            return .failed("The latest release's version (\(release.tag)) isn't a plain version number; see the release page.")
        }
        // (This copy's own version unreadable: it can't say whether it's up to date.)
        guard UpdateRules.versionParts(currentVersion) != nil else {
            return .failed("This copy's version can't be read, so it can't compare; see the release page.")
        }
        guard UpdateRules.isNewer(release.tag, than: currentVersion) else {
            return .upToDate(latest: UpdateRules.plainVersion(release.tag))
        }
        guard let offer = UpdateRules.offer(from: release, zipName: Config.releaseZipName,
                                            downloadPrefix: Config.releaseDownloadPrefix) else {
            return .failed("A newer version is out, but its download can't be checked. Use the release page instead.")
        }
        return .available(offer)
    }

    // MARK: Download and check

    /// Downloads the offer's zip, checks it and unzips it. Answers on the main thread with
    /// the checked app, ready to swap in, or a message saying what went wrong.
    static func download(_ offer: ReleaseOffer, completion: @escaping (Result<URL, UpdateFailure>) -> Void) {
        guard let url = URL(string: offer.zipURL) else {
            completion(.failure(UpdateFailure("The download address is not valid.")))
            return
        }
        log.notice("update.download started version=\(offer.version, privacy: .public)")
        session.downloadTask(with: url) { file, response, error in
            // The downloaded file is deleted when this returns, so it is moved first.
            let result = prepare(file: file, response: response, error: error, offer: offer)
            switch result {
            case .success:
                log.notice("update.download ok version=\(offer.version, privacy: .public)")
            case .failure(let failure):
                log.error("update.download failed reason=\(failure.message, privacy: .public)")
            }
            DispatchQueue.main.async { completion(result) }
        }.resume()
    }

    private static func prepare(file: URL?, response: URLResponse?, error: Error?,
                                offer: ReleaseOffer) -> Result<URL, UpdateFailure> {
        if let error {
            return .failure(UpdateFailure("The download stopped: \(error.localizedDescription)"))
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (300..<400).contains(status) { return .failure(UpdateFailure(redirectRefused)) }
        guard status == 200, let file else {
            return .failure(UpdateFailure("The download failed (code \(status)). Try again later."))
        }
        let fileManager = FileManager.default
        let folder = fileManager.temporaryDirectory
            .appendingPathComponent(Config.updateFolderPrefix + UUID().uuidString)
        let zip = folder.appendingPathComponent(Config.releaseZipName)
        do {
            try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
            try fileManager.moveItem(at: file, to: zip)
        } catch {
            if fileManager.fileExists(atPath: folder.path) { removeLogged(folder) }
            return .failure(UpdateFailure("The download couldn't be saved: \(error.localizedDescription)"))
        }
        let failed: (String) -> Result<URL, UpdateFailure> = { message in
            removeLogged(folder)
            return .failure(UpdateFailure(message))
        }

        let sha = (try? Data(contentsOf: zip, options: .mappedIfSafe))
            .map { SHA256.hash(data: $0).map { String(format: "%02x", $0) }.joined() }
        let app = folder.appendingPathComponent("\(Config.appName).app")
        switch UpdateRules.checkDownload(sha: sha, expectedSHA: offer.sha256,
                                         unzip: { run(Config.unzipTool, ["-x", "-k", zip.path, folder.path]) },
                                         isExpectedApp: { isExpectedApp(app, version: offer.version) },
                                         runsHere: { runsOnThisMac(app) }) {
        case .passed: return .success(app)
        case .unreadable: return failed("The download couldn't be read.")
        case .wrongChecksum: return failed("The download doesn't match GitHub's checksum, so it wasn't used.")
        case .unzipFailed: return failed("The download couldn't be unzipped.")
        case .wrongApp:
            return failed("The downloaded app isn't the expected \(Config.appName) \(offer.version), or it's incomplete, so it wasn't used.")
        case .cannotRunHere:
            return failed("\(Config.appName) \(offer.version) can't be confirmed to run on this Mac (its macOS version or processor), so this version stays.")
        }
    }

    /// The app is Lockjaw at that version, complete, and signed with Lockjaw's identifier (so
    /// its permissions carry over). The signature is ad-hoc: this proves the app is whole and
    /// is Lockjaw, not who built it; the download itself is trusted through GitHub's
    /// connection and checksum.
    static func isExpectedApp(_ app: URL, version: String) -> Bool {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        guard UpdateRules.isExpectedInfo(bundleID: info?["CFBundleIdentifier"] as? String,
                                         version: info?["CFBundleShortVersionString"] as? String,
                                         expectedVersion: version) else { return false }
        return run(Config.codesignTool, UpdateRules.codesignCheckArguments(app.path))
    }

    /// The app can run on this Mac (its minimum macOS, and code for this processor): the swap
    /// deletes the old copy, so one that can't start would leave no Lockjaw.
    static func runsOnThisMac(_ app: URL) -> Bool {
        let info = NSDictionary(contentsOf: app.appendingPathComponent("Contents/Info.plist"))
        let runs = UpdateRules.runsHere(minimumSystem: info?["LSMinimumSystemVersion"] as? String,
                                        running: ProcessInfo.processInfo.operatingSystemVersion,
                                        architectures: Bundle(url: app)?.executableArchitectures?.map(\.intValue),
                                        current: currentArchitecture)
        if !runs { log.error("update.check-app cannot-run-here") }
        return runs
    }

    /// This Mac's processor, as Bundle lists architectures.
    private static var currentArchitecture: Int {
        #if arch(arm64)
        return NSBundleExecutableArchitectureARM64
        #else
        return NSBundleExecutableArchitectureX86_64
        #endif
    }

    /// Removes an update folder; a failure is logged (the next start tries again).
    private static func removeLogged(_ folder: URL) {
        do {
            try FileManager.default.removeItem(at: folder)
        } catch {
            log.error("update.cleanup failed folder=\(folder.lastPathComponent, privacy: .public) error=\(error.localizedDescription, privacy: .public)")
        }
    }

    /// Removes a staged update (its whole folder: the zip and the app).
    static func discard(_ stagedApp: URL?) {
        // Only ever an update download's own folder.
        guard let stagedApp,
              UpdateRules.isUpdateFolder(stagedApp.deletingLastPathComponent().lastPathComponent) else { return }
        removeLogged(stagedApp.deletingLastPathComponent())
    }

    /// At start: removes update folders a crash or a quit mid-download left in the temp folder
    /// (the helper removes its own when it swaps or gives up; one that waited too long for the
    /// quit leaves it).
    static func removeLeftoverDownloads() {
        let fileManager = FileManager.default
        let temp = fileManager.temporaryDirectory
        let names = (try? fileManager.contentsOfDirectory(atPath: temp.path)) ?? []
        for name in names where UpdateRules.isUpdateFolder(name) {
            removeLogged(temp.appendingPathComponent(name))
        }
    }

    /// Runs a system tool and waits, at most Config.updateToolTimeout (then it is stopped);
    /// true when it ends without an error.
    private static func run(_ tool: String, _ arguments: [String]) -> Bool {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: tool)
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        do {
            try process.run()
        } catch {
            log.error("update.tool start-failed tool=\(tool, privacy: .public)")
            return false
        }
        if finished.wait(timeout: .now() + Config.updateToolTimeout) == .timedOut {
            process.terminate()
            log.error("update.tool timed-out tool=\(tool, privacy: .public)")
            return false
        }
        return process.terminationStatus == 0
    }

    // MARK: Swap

    /// Starts the helper (UpdateRules.installScript) that waits for this copy to quit, swaps
    /// in the checked app and opens it. Call right before quitting; false when the staged
    /// app is gone or no longer checks out, or the helper couldn't start (then nothing changes).
    static func installOnQuit(stagedApp: URL, version: String) -> Bool {
        // (Also that its folder can still be changed: otherwise the quit would be for nothing.)
        guard isExpectedApp(stagedApp, version: version), runsOnThisMac(stagedApp), canReplaceApp else {
            log.error("update.install staged-app-failed-recheck")
            return false
        }
        let tries = Int((Config.updateQuitWaitSeconds / Config.updateQuitPollSeconds).rounded())
        let process = Process()
        process.executableURL = URL(fileURLWithPath: Config.shellTool)
        process.arguments = ["-c", UpdateRules.installScript, Config.updateFolderPrefix]
            + UpdateRules.helperArguments(pid: ProcessInfo.processInfo.processIdentifier, stagedApp: stagedApp.path,
                                          installedApp: Bundle.main.bundleURL.path, tries: tries,
                                          pause: Config.updateQuitPollSeconds, opener: Config.openTool,
                                          registrar: Config.launchServicesRegister,
                                          maxWaitSeconds: Int(Config.updateHelperMaxWaitSeconds),
                                          logger: Config.systemLogger, mover: Config.moveTool,
                                          copier: Config.copyTool, alerter: Config.alertTool)
        do {
            try process.run()
        } catch {
            log.error("update.install helper-failed error=\(error.localizedDescription, privacy: .public)")
            return false
        }
        UserDefaults.standard.set(version, forKey: SettingsKeys.updateExpectedVersion)
        log.notice("update.install started")
        return true
    }

    /// After a Restart to Update: whether the new version really came up. Nil when no update
    /// was started; otherwise the version that was expected and whether it's running now.
    static func takeInstallResult() -> (expected: String, applied: Bool)? {
        let defaults = UserDefaults.standard
        guard let expected = defaults.string(forKey: SettingsKeys.updateExpectedVersion) else { return nil }
        defaults.removeObject(forKey: SettingsKeys.updateExpectedVersion)
        return (expected, UpdateRules.updateApplied(expected: expected, running: currentVersion))
    }
}

struct UpdateFailure: Error {
    let message: String
    init(_ message: String) { self.message = message }
}
