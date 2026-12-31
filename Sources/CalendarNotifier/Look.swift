import AppKit
import SwiftUI

// Rules for the whole app:
// - Icons and text on controls have the normal text color. Gray is for secondary text and for what is off or
//   not ready yet.
// - Buttons that stand on their own are clear glass, never tinted. The camera button is flat gray until it is time to join.
//   An X is a plain icon. Cards, tiles, event pills and the busy status are flat.
// - Red and yellow only show as dots and on the warnings at the top.

extension View {
    func controlGlass(_ shape: some Shape, isShown: Bool = true) -> some View {
        glassEffect(isShown ? .regular : .identity, in: shape)
    }

    func flatCard(_ shape: some Shape, tint: Color? = nil, lightTintOpacity: Double = 0.15) -> some View {
        modifier(FlatCard(shape: shape, tint: tint, lightTintOpacity: lightTintOpacity))
    }

    /// Goes on the frame of an icon. The gap keeps the dot apart from the icon.
    func warningDot(_ dot: WarningDot?, gap: CGFloat = 1) -> some View { modifier(DottedIcon(dot: dot, gap: gap)) }
}

/// The dots in the menu and on the menu bar icon.
enum WarningDot {
    case red, yellow

    /// Apple's yellow hardly shows on light glass, and Apple's red looks too bright beside a darker yellow. Both are the same
    /// in light and dark mode, because the menu bar can be dark while the menu is light.
    var color: NSColor {
        switch self {
        case .red: NSColor(srgbRed: 0.9, green: 0.235, blue: 0.22, alpha: 1)
        case .yellow: NSColor(srgbRed: 0.94, green: 0.66, blue: 0, alpha: 1)
        }
    }
}

private struct DottedIcon: ViewModifier {
    let dot: WarningDot?
    let gap: CGFloat

    func body(content: Content) -> some View {
        content
            .mask {
                DotGap(size: dot == nil ? 0 : Self.size + 2 * gap, center: Self.center).fill(style: FillStyle(eoFill: true))
            }
            .overlay(alignment: .bottomTrailing) {
                if let dot { Image(nsImage: dot == .red ? Self.red : Self.yellow).offset(x: Self.offset, y: Self.offset) }
            }
    }

    private static let size: CGFloat = 6
    private static let offset: CGFloat = 1
    /// From the bottom right corner of the icon.
    private static let center = offset - size / 2

    private static let red = image(.red)
    private static let yellow = image(.yellow)

    /// An image, because glass blends a shape's color with what is under it.
    private static func image(_ dot: WarningDot) -> NSImage {
        NSImage(size: NSSize(width: size, height: size), flipped: false) { rect in
            dot.color.setFill()
            NSBezierPath(ovalIn: rect).fill()
            return true
        }
    }
}

/// Everything except a circle at the bottom right.
private struct DotGap: Shape {
    let size: CGFloat
    let center: CGFloat

    func path(in rect: CGRect) -> Path {
        Path { path in
            // Some icons stick out of their frame.
            path.addRect(rect.insetBy(dx: -4, dy: -4))
            path.addEllipse(
                in: CGRect(x: rect.maxX + center - size / 2, y: rect.maxY + center - size / 2, width: size, height: size))
        }
    }
}

private struct FlatCard<S: Shape>: ViewModifier {
    let shape: S
    let tint: Color?
    let lightTintOpacity: Double
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        // The same fill or tint hardly stands out from the window in dark mode.
        let isDark = colorScheme == .dark
        content.background(
            tint.map { AnyShapeStyle($0.opacity(isDark ? 0.25 : lightTintOpacity)) }
                ?? (isDark ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.quinary)),
            in: shape)
    }
}

extension Color {
    static let mutedRed = Color.red.mix(with: .primary, by: 0.5)
    /// Mixing yellow like the red would turn it into olive.
    static func mutedYellow(in scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 1, green: 0.87, blue: 0.34) : Color(red: 0.48, green: 0.36, blue: 0)
    }
    /// Apple's yellow looks beige as a tint in light mode. This one needs a stronger tint there too.
    static func warningYellow(in scheme: ColorScheme) -> Color {
        scheme == .dark ? .yellow : Color(red: 1, green: 0.88, blue: 0)
    }
    static let busyOrange = Color.orange.mix(with: .primary, by: 0.4)

    init?(hex: String) {
        guard hex.count == 7, let value = Int(hex.dropFirst(), radix: 16) else { return nil }
        self.init(red: Double(value >> 16 & 255) / 255, green: Double(value >> 8 & 255) / 255, blue: Double(value & 255) / 255)
    }
}
