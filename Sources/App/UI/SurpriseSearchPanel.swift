import AppKit

/// The look-alike search bar a stranger gets from Cmd+Space or the Spotlight icon while
/// locked. Keys never reach it directly: the lock catches them and feeds the text here.
final class SurpriseSearchPanel {
    private static let width: CGFloat = 640
    private static let barHeight: CGFloat = 58
    private static let rowHeight: CGFloat = 44
    private static let padding: CGFloat = 8

    /// A row was clicked (index into the shown results).
    var onPick: ((Int) -> Void)?

    private let panel = Glass.panel(size: NSSize(width: width, height: barHeight))
    private let glass = Glass.blur(cornerRadius: 18)
    private let magnifier = Glass.symbol("magnifyingglass", size: 20,
                                         color: NSColor.white.withAlphaComponent(0.7))
    private let field = NSTextField(labelWithString: "")
    private let caret = NSView()
    private var rows: [NSView] = []

    init() {
        panel.contentView = glass
        field.font = .systemFont(ofSize: 22, weight: .regular)
        field.lineBreakMode = .byTruncatingHead
        glass.addSubview(magnifier)
        glass.addSubview(field)
        caret.wantsLayer = true
        caret.layer?.backgroundColor = NSColor.controlAccentColor.cgColor
        glass.addSubview(caret)
        let blink = CABasicAnimation(keyPath: "opacity")
        blink.fromValue = 1
        blink.toValue = 0
        blink.duration = 0.55
        blink.autoreverses = true
        blink.repeatCount = .infinity
        caret.layer?.add(blink, forKey: "blink")
    }

    var isVisible: Bool { panel.isVisible }

    var clickArea: CGRect? {
        panel.isVisible ? Glass.quartzRect(panel.frame) : nil
    }

    func show(on screen: NSScreen?) {
        update(query: "", results: [], selected: 0, icon: { _ in NSImage() })
        if let frame = (screen ?? Glass.activeScreen)?.frame {
            let top = frame.maxY - frame.height * 0.22
            panel.setFrameTopLeftPoint(NSPoint(x: frame.midX - Self.width / 2, y: top))
        }
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        Glass.fade(panel, to: 1, duration: 0.12)
    }

    func hide() {
        guard panel.isVisible else { return }
        Glass.fade(panel, to: 0, duration: 0.12) { [weak self] in
            guard let self, self.panel.alphaValue == 0 else { return }
            self.panel.orderOut(nil)
        }
    }

    func update(query: String, results: [AppCatalog.Entry], selected: Int,
                icon: (AppCatalog.Entry) -> NSImage) {
        let height = Self.barHeight
            + (results.isEmpty ? 0 : CGFloat(results.count) * Self.rowHeight + Self.padding * 2)
        let topLeft = NSPoint(x: panel.frame.minX, y: panel.frame.maxY)
        panel.setContentSize(NSSize(width: Self.width, height: height))
        panel.setFrameTopLeftPoint(topLeft)
        glass.frame = NSRect(x: 0, y: 0, width: Self.width, height: height)

        let barY = height - Self.barHeight
        magnifier.frame = NSRect(x: 18, y: barY + 17, width: 24, height: 24)
        field.stringValue = query.isEmpty ? "Spotlight Search" : query
        field.textColor = query.isEmpty ? NSColor.white.withAlphaComponent(0.4) : .white
        let textWidth = min(query.isEmpty ? 0 : field.intrinsicContentSize.width, Self.width - 90)
        field.frame = NSRect(x: 52, y: barY + 15, width: Self.width - 70, height: 28)
        caret.frame = NSRect(x: 52 + textWidth + 1, y: barY + 17, width: 2, height: 24)

        rows.forEach { $0.removeFromSuperview() }
        rows = results.enumerated().map { index, entry in
            let y = barY - Self.padding - CGFloat(index + 1) * Self.rowHeight
            return makeRow(entry, icon: icon(entry), selected: index == selected, index: index,
                           frame: NSRect(x: Self.padding, y: y, width: Self.width - Self.padding * 2,
                                         height: Self.rowHeight))
        }
        rows.forEach { glass.addSubview($0) }
    }

    private func makeRow(_ entry: AppCatalog.Entry, icon: NSImage, selected: Bool, index: Int,
                         frame: NSRect) -> NSView {
        let row = ClickView(frame: frame)
        row.wantsLayer = true
        row.layer?.cornerRadius = 9
        row.layer?.backgroundColor = selected
            ? NSColor.controlAccentColor.withAlphaComponent(0.85).cgColor
            : NSColor.clear.cgColor
        let image = NSImageView(frame: NSRect(x: 10, y: 6, width: 32, height: 32))
        image.image = icon
        let name = NSTextField(labelWithString: entry.name)
        name.font = .systemFont(ofSize: 15, weight: selected ? .semibold : .regular)
        name.textColor = .white
        name.frame = NSRect(x: 52, y: 12, width: frame.width - 60, height: 20)
        row.addSubview(image)
        row.addSubview(name)
        row.onClick = { [weak self] in self?.onPick?(index) }
        return row
    }
}
