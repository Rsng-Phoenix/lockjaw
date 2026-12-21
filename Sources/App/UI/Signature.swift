import SwiftUI

/// BlackWolf wolf-head mark, drawn on a 12x12 grid: two ears, angular jaw, eye notches
/// (even-odd fill). Same mark as the other BlackWolf apps.
struct WolfMark: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 12
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * unit, y: rect.minY + y * unit)
        }
        var path = Path()
        path.addLines([point(0, 0), point(4.2, 3.6), point(7.8, 3.6), point(12, 0),
                       point(11.2, 7.2), point(6, 12), point(0.8, 7.2)])
        path.closeSubpath()
        path.addLines([point(3.2, 5.6), point(5.2, 6.6), point(3.6, 7.2)])
        path.closeSubpath()
        path.addLines([point(8.8, 5.6), point(6.8, 6.6), point(8.4, 7.2)])
        path.closeSubpath()
        return path
    }
}

/// Hover flag for Signature. A plain ObservableObject, not @State: in the macOS 27 SDK
/// @State is a macro whose plugin is not in the Command Line Tools.
final class HoverState: ObservableObject {
    @Published var isOn = false
}

/// BlackWolf signature at the bottom of Settings: quiet until hovered.
struct Signature: View {
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 8) {
            Rectangle().fill(.tertiary).frame(width: 34, height: 1)
            WolfMark()
                .fill(Color.accentColor, style: FillStyle(eoFill: true))
                .frame(width: 11, height: 11)
            Text("BlackWolf")
                .font(.system(size: 11, weight: .semibold))
                .tracking(1)
                .foregroundStyle(.secondary)
            Rectangle().fill(.tertiary).frame(width: 34, height: 1)
        }
        .opacity(hover.isOn ? 1 : 0.55)
        .animation(.easeOut(duration: 0.2), value: hover.isOn)
        .onHover { hover.isOn = $0 }
        .help("BlackWolf\u{2122}")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Made by BlackWolf")
    }
}
