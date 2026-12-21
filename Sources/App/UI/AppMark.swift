import AppKit
import SwiftUI

/// The app's icon inside its own windows. The Finder icon is fixed (dark), because a
/// theme-switching app icon needs Apple's asset compiler from full Xcode; inside the app
/// the mark follows the Mac's light or dark mode.
struct AppMark: View {
    @Environment(\.colorScheme) private var colorScheme
    var size: CGFloat

    var body: some View {
        Image(nsImage: Self.image(dark: colorScheme == .dark))
            .resizable()
            .interpolation(.high)
            .frame(width: size, height: size)
            .accessibilityHidden(true)
    }

    private static func image(dark: Bool) -> NSImage {
        let name = dark ? Config.markResourceDark : Config.markResourceLight
        return Bundle.main.image(forResource: name) ?? NSApp.applicationIconImage
    }
}

/// The header at the top of Settings and the Quit window.
struct AppHeader: View {
    var subtitle: String

    var body: some View {
        HStack(spacing: 12) {
            AppMark(size: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(Config.appName).font(.title2.weight(.semibold))
                Text(subtitle).font(.callout).foregroundStyle(.secondary)
            }
        }
    }
}
