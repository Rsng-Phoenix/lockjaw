import Foundation

/// The rules behind Check for Updates, kept free of networking so the checks can test them.
/// The networking itself is in App/Updater.swift (the only file in Lockjaw that goes online).

/// The part of GitHub's "latest release" answer that Lockjaw reads.
struct LatestRelease: Decodable {
    struct Asset: Decodable {
        let name: String
        let downloadURL: String
        /// "sha256:<hex>", worked out by GitHub when the file was uploaded.
        let digest: String?

        enum CodingKeys: String, CodingKey {
            case name
            case downloadURL = "browser_download_url"
            case digest
        }
    }

    let tag: String
    let assets: [Asset]

    enum CodingKeys: String, CodingKey {
        case tag = "tag_name"
        case assets
    }
}

/// A newer version that can be installed: where its zip is and what its SHA-256 must be.
struct ReleaseOffer: Equatable {
    let version: String
    let zipURL: String
    let sha256: String
}

/// The checks a download goes through before it's kept, in order (each only after the one
/// before passed): GitHub's checksum, unzipping, then the app itself.
enum DownloadCheck: Equatable {
    case passed, unreadable, wrongChecksum, unzipFailed, wrongApp, cannotRunHere
}

enum UpdateRules {
    private static let hexDigits = Set("0123456789abcdef")
    private static let digestPrefix = "sha256:"

    /// "v1.0.10" or "1.0.10" → [1, 0, 10]; nil when it isn't plain numbers and dots.
    static func versionParts(_ text: String) -> [Int]? {
        var version = Substring(text.trimmingCharacters(in: .whitespaces))
        if version.first == "v" || version.first == "V" { version = version.dropFirst() }
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        var numbers: [Int] = []
        for part in parts {
            // Digits only: Int() alone would also take "+1".
            guard !part.isEmpty, part.count <= 9, part.allSatisfy({ ("0"..."9").contains($0) }),
                  let number = Int(part) else { return nil }
            numbers.append(number)
        }
        return numbers
    }

    /// A release tag without its leading "v": "v1.0.3" → "1.0.3".
    static func plainVersion(_ tag: String) -> String {
        let trimmed = tag.trimmingCharacters(in: .whitespaces)
        return trimmed.first == "v" || trimmed.first == "V" ? String(trimmed.dropFirst()) : trimmed
    }

    /// Whether `latest` is newer than `current`. Missing parts count as 0 (1.1 = 1.1.0);
    /// anything that isn't a plain version is never newer.
    static func isNewer(_ latest: String, than current: String) -> Bool {
        guard let new = versionParts(latest), let old = versionParts(current) else { return false }
        for index in 0..<max(new.count, old.count) {
            let newPart = index < new.count ? new[index] : 0
            let oldPart = index < old.count ? old[index] : 0
            if newPart != oldPart { return newPart > oldPart }
        }
        return false
    }

    /// Whether two versions are the same number ("1.0" = "1.0.0", "01.0.4" = "1.0.4").
    static func sameVersion(_ first: String, _ second: String) -> Bool {
        guard versionParts(first) != nil, versionParts(second) != nil else { return false }
        return !isNewer(first, than: second) && !isNewer(second, than: first)
    }

    /// Whether a download link is really under the release download address: https, the same
    /// host, the same path start, and no ".." that could climb out of it.
    static func isReleaseDownload(_ link: String, prefix: String) -> Bool {
        guard let url = URLComponents(string: link), let base = URLComponents(string: prefix),
              url.scheme == "https", url.host?.lowercased() == base.host?.lowercased(),
              url.port == nil, url.user == nil, url.query == nil else { return false }
        let parts = url.path.split(separator: "/")
        return !parts.contains("..") && !parts.contains(".") && url.path.hasPrefix(base.path)
    }

    /// Whether a download may follow a redirect there: https, and only GitHub's own hosts.
    static func isAllowedRedirect(_ url: URL?) -> Bool {
        guard let url, url.scheme == "https", url.port == nil, let host = url.host?.lowercased() else { return false }
        return Config.updateAllowedHosts.contains(host)
            || Config.updateAllowedHostSuffixes.contains { $0.hasPrefix(".") && host.hasSuffix($0) }
    }

    /// The new app can run on this Mac: its minimum macOS ("14.0"; none given = any) is at most
    /// the running one, and it has code for this Mac's processor (`architectures`: what the
    /// bundle lists; unreadable = no). Checked before the swap, which deletes the old app.
    static func runsHere(minimumSystem: String?, running: OperatingSystemVersion,
                         architectures: [Int]?, current: Int) -> Bool {
        guard let architectures, architectures.contains(current) else { return false }
        guard let minimumSystem else { return true }
        let parts = minimumSystem.split(separator: ".").map { Int($0) }
        guard !parts.isEmpty, !parts.contains(nil) else { return false }
        let needed = parts.compactMap { $0 } + [0, 0]
        let have = [running.majorVersion, running.minorVersion, running.patchVersion]
        for index in 0..<3 where needed[index] != have[index] { return needed[index] < have[index] }
        return true
    }

    /// A downloaded app's Info.plist values are Lockjaw's, at the expected version.
    static func isExpectedInfo(bundleID: String?, version: String?, expectedVersion: String) -> Bool {
        guard bundleID == Config.bundleID, let version else { return false }
        return sameVersion(version, expectedVersion)
    }

    /// codesign's requirement: signed with Lockjaw's identifier (used by the app and by the
    /// swap helper, which gets it as an argument).
    static var codesignRequirement: String { "-R=identifier \"\(Config.bundleID)\"" }

    /// codesign's check flags: complete and unchanged (shared by the app and the swap helper).
    static let codesignCheckFlags = ["--verify", "--deep", "--strict"]

    /// codesign's check: complete, unchanged, and signed with Lockjaw's identifier.
    static func codesignCheckArguments(_ path: String) -> [String] {
        codesignCheckFlags + [codesignRequirement, path]
    }

    /// Whether a temp folder name is one of Lockjaw's update downloads.
    static func isUpdateFolder(_ name: String) -> Bool {
        name.hasPrefix(Config.updateFolderPrefix) && name.count > Config.updateFolderPrefix.count
    }

    /// After a Restart to Update: did the expected version (or a newer one, installed by hand
    /// since) come up?
    static func updateApplied(expected: String, running: String) -> Bool {
        sameVersion(expected, running) || isNewer(running, than: expected)
    }

    /// A download's checks in order. `sha`: its SHA-256 (nil when it couldn't be read).
    static func checkDownload(sha: String?, expectedSHA: String, unzip: () -> Bool,
                              isExpectedApp: () -> Bool, runsHere: () -> Bool) -> DownloadCheck {
        guard let sha else { return .unreadable }
        guard sha == expectedSHA else { return .wrongChecksum }
        guard unzip() else { return .unzipFailed }
        guard isExpectedApp() else { return .wrongApp }
        return runsHere() ? .passed : .cannotRunHere
    }

    /// The helper's arguments, in its order (one place, used by the app and the checks).
    /// `logger` records the helper's exit code in the system log; `mover` renames (mv).
    static func helperArguments(pid: Int32, stagedApp: String, installedApp: String, tries: Int,
                                pause: TimeInterval, opener: String, registrar: String,
                                maxWaitSeconds: Int, logger: String, mover: String, copier: String,
                                alerter: String) -> [String] {
        [String(pid), stagedApp, installedApp, String(tries), String(pause), codesignRequirement,
         opener, registrar, Config.updateFolderPrefix, String(maxWaitSeconds), logger, mover, copier,
         alerter]
    }

    /// The helper that swaps the app after Lockjaw quits (arguments: helperArguments). It:
    /// - waits for the pid to end, then copies the new app next to the installed one
    ///   ("<app>.new") and checks it there (codesign requirement); the installed app is only
    ///   touched once the new copy is complete and checked: two renames swap them;
    /// - if the new copy can't be made or fails its check: leaves the installed app as it was,
    ///   reopens it (exit 2);
    /// - if the installed app can't be renamed aside, or an old "<app>.previous" / "<app>.new"
    ///   can't be removed: swaps nothing, reopens it (exit 6);
    /// - if the pid is still there after the tries: swaps nothing, waits for the quit, then
    ///   reopens the app as it was (exit 1);
    /// - if the staged folder isn't named like an update download: touches nothing, waits for
    ///   the quit and reopens the app (exit 3);
    /// - if it has waited maxWaitSeconds for the quit and it still hasn't happened: gives up
    ///   without reopening (exit 4; the next start removes the staged folder);
    /// - if the second rename fails, the old app is renamed back and reopened (exit 7); if even
    ///   that fails: leaves it as "<app>.previous" and shows it in Finder (exit 5).
    /// It reopens the app and removes the staged folder (exit 0) after a swap. Every exit code
    /// goes to the system log ("update.helper exit=N").
    /// (Plain macOS tools stay written in the script; those the app also runs, or the checks
    /// stand in for, come from Config or the arguments.)
    static var installScript: String { """
    pid="$1"; new="$2"; dest="$3"; tries="$4"; pause="$5"; requirement="$6"; opener="$7"; registrar="$8"; prefix="$9"; maxwait="${10}"; logger="${11}"; mover="${12}"; copier="${13}"; alerter="${14}"
    trap '"$logger" -t \(Config.appName) "update.helper exit=$?"' EXIT
    staged="$(/usr/bin/dirname "$new")"
    # (maxwait counts these 1-second waits.)
    wait_quit() { w=0; while kill -0 "$pid" 2>/dev/null; do w=$((w + 1)); [ "$w" -gt "$maxwait" ] && exit 4; /bin/sleep 1; done; }
    case "$(/usr/bin/basename "$staged")" in "$prefix"?*) ;; *) wait_quit; "$opener" "$dest"; exit 3 ;; esac
    i=0
    while kill -0 "$pid" 2>/dev/null; do
        i=$((i + 1))
        if [ "$i" -gt "$tries" ]; then
            wait_quit; /bin/rm -rf "$staged"; "$opener" "$dest"; exit 1
        fi
        /bin/sleep "$pause"
    done
    old="$dest.previous"; fresh="$dest.new"
    give_up() { /bin/rm -rf "$fresh" "$staged"; "$opener" "$dest"; exit "$1"; }
    /bin/rm -rf "$old" "$fresh"
    if [ -e "$old" ] || [ -e "$fresh" ]; then give_up 6; fi
    if ! "$copier" "$new" "$fresh" || ! \(Config.codesignTool) \(codesignCheckFlags.joined(separator: " ")) "$requirement" "$fresh"; then
        give_up 2
    fi
    if ! "$mover" "$dest" "$old"; then give_up 6; fi
    if ! "$mover" "$fresh" "$dest"; then
        if "$mover" "$old" "$dest"; then give_up 7; fi
        # The app isn't where it was and no Lockjaw is left to say so: an alert says what to
        # do, and Finder shows the old copy.
        /bin/rm -rf "$staged"; "$opener" -R "$old"
        "$alerter" -e '\(brokenSwapAlert)' >/dev/null 2>&1 &
        exit 5
    fi
    /bin/rm -rf "$old" || "$logger" -t \(Config.appName) "update.helper previous-left"
    /usr/bin/xattr -dr com.apple.quarantine "$dest" 2>/dev/null
    # (A fresh date makes Finder show the new icon.)
    /usr/bin/touch "$dest"
    "$registrar" -f "$dest" 2>/dev/null
    /bin/rm -rf "$staged"
    "$opener" "$dest"
    exit 0
    """ }

    /// The AppleScript line for exit 5 (no single quotes: it sits in single quotes in the script).
    static var brokenSwapAlert: String {
        "display alert \"The \(Config.appName) update did not finish\" message \"The old version is next to where it was, as "
            + "\(Config.appName).app.previous (a checked \(Config.appName).app.new may be there too). To get "
            + "\(Config.appName) back, run the install command from "
            + "\(Config.projectPageURL).\""
    }

    /// GitHub's asset digest "sha256:<64 hex digits>" → the lowercase hex, or nil.
    static func sha256Hex(fromDigest digest: String?) -> String? {
        guard let digest = digest?.lowercased(), digest.hasPrefix(digestPrefix) else { return nil }
        let hex = String(digest.dropFirst(digestPrefix.count))
        guard hex.count == 64, hex.allSatisfy({ hexDigits.contains($0) }) else { return nil }
        return hex
    }

    /// What to offer from a release: its zip, only from this app's own GitHub releases and
    /// only with GitHub's SHA-256 (without one the download can't be checked, so no offer).
    static func offer(from release: LatestRelease, zipName: String,
                      downloadPrefix: String) -> ReleaseOffer? {
        guard versionParts(release.tag) != nil,
              let asset = release.assets.first(where: { $0.name == zipName }),
              isReleaseDownload(asset.downloadURL, prefix: downloadPrefix),
              let sha = sha256Hex(fromDigest: asset.digest) else { return nil }
        return ReleaseOffer(version: plainVersion(release.tag), zipURL: asset.downloadURL, sha256: sha)
    }
}
