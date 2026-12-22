import AppKit
import ApplicationServices
import UniformTypeIdentifiers

/// The apps the fake search lists: names and icons read once from the Applications
/// folders, narrowed to the owner's picks and joined by names they added (Settings → Fake
/// search). Nothing is ever opened.
final class AppCatalog {
    struct Entry {
        let name: String
        /// nil for a name the owner added that isn't installed (plain app icon).
        let url: URL?
    }

    /// Every installed app's name, A to Z, for picking in Settings.
    var installedNames: [String] {
        entries.map(\.name).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }

    private(set) var entries: [Entry] = []
    private var iconCache: [String: NSImage] = [:]

    private var loaded = false

    /// Scans the installed apps once, in the background; only when the fake search is on.
    func loadIfNeeded() {
        guard !loaded else { return }
        loaded = true
        DispatchQueue.global(qos: .utility).async {
            let found = Self.scan()
            DispatchQueue.main.async { self.entries = found }
        }
    }

    func search(_ query: String) -> [Entry] {
        let settings = AppSettings.shared
        let installed = Dictionary(entries.map { ($0.name, $0) }, uniquingKeysWith: { first, _ in first })
        let names = SearchList.names(installed: entries.map(\.name),
                                     onlyChosen: settings.surpriseOnlyChosen,
                                     chosen: settings.surpriseChosenApps,
                                     extras: settings.surpriseExtraNames)
        return AppSearch.rank(names, query: query, limit: Config.surpriseResultsLimit)
            .map { installed[$0] ?? Entry(name: $0, url: nil) }
    }

    func icon(for entry: Entry) -> NSImage {
        if let cached = iconCache[entry.name] { return cached }
        let icon = entry.url.map { NSWorkspace.shared.icon(forFile: $0.path) }
            ?? NSWorkspace.shared.icon(for: .applicationBundle)
        iconCache[entry.name] = icon
        return icon
    }

    private static func scan() -> [Entry] {
        let manager = FileManager.default
        var seen = Set<String>()
        var result: [Entry] = []
        for folder in Config.surpriseAppFolders {
            let root = URL(fileURLWithPath: (folder as NSString).expandingTildeInPath)
            let rootDepth = root.pathComponents.count
            guard let walker = manager.enumerator(at: root, includingPropertiesForKeys: nil,
                                                  options: [.skipsHiddenFiles,
                                                            .skipsPackageDescendants]) else { continue }
            for case let item as URL in walker {
                if item.pathComponents.count - rootDepth >= Config.surpriseAppFolderDepth {
                    walker.skipDescendants()
                }
                guard item.pathExtension == "app" else { continue }
                let name = item.deletingPathExtension().lastPathComponent
                if seen.insert(name).inserted { result.append(Entry(name: name, url: item)) }
            }
        }
        return result
    }
}

/// What a blocked click landed on, for the surprise: the Spotlight icon in the menu bar,
/// a Dock icon or a Stage Manager thumbnail. Asks macOS's accessibility service what is
/// under the point (Lockjaw already has that permission); reads only which app owns the
/// item and its label, never screen content.
enum ClickTarget: String {
    case spotlightIcon = "spotlight-icon"
    case dock
    case stageManager = "stage-manager"
    case other

    static func at(_ location: CGPoint) -> ClickTarget {
        let system = AXUIElementCreateSystemWide()
        AXUIElementSetMessagingTimeout(system, Config.menuBarLookupTimeout)
        var element: AXUIElement?
        guard AXUIElementCopyElementAtPosition(system, Float(location.x), Float(location.y),
                                               &element) == .success,
              let element else { return .other }
        var pid: pid_t = 0
        AXUIElementGetPid(element, &pid)
        let owner = NSRunningApplication(processIdentifier: pid)?.bundleIdentifier ?? "unknown"
        let target = classify(owner: owner, element: element, location: location)
        log.notice("lock.click owner=\(owner, privacy: .public) target=\(target.rawValue, privacy: .public)")
        return target
    }

    private static func classify(owner: String, element: AXUIElement,
                                 location: CGPoint) -> ClickTarget {
        switch owner {
        case Config.spotlightBundleID: return .spotlightIcon
        case Config.dockBundleID: return .dock
        case Config.stageManagerBundleID: return .stageManager
        default: break
        }
        guard isInMenuBar(location) else { return .other }
        let label = [kAXDescriptionAttribute, kAXTitleAttribute, "AXIdentifier"]
            .map { text(element, $0) }
            .joined(separator: " ")
        return label.localizedCaseInsensitiveContains("spotlight") ? .spotlightIcon : .other
    }

    /// The top strip of any screen, where the menu bar sits (Quartz coordinates).
    private static func isInMenuBar(_ location: CGPoint) -> Bool {
        let height = NSStatusBar.system.thickness + 4
        return NSScreen.screens.contains { screen in
            let frame = Glass.quartzRect(screen.frame)
            return frame.contains(location) && location.y - frame.minY <= height
        }
    }

    private static func text(_ element: AXUIElement, _ attribute: String) -> String {
        var value: AnyObject?
        AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
        return value as? String ?? ""
    }
}
