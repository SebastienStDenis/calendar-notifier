import SwiftUI

/// How the menu looks. Chosen in the settings.
enum InterfaceStyle: String, CaseIterable {
    case glass, frosted, tinted, flat, plain, grouped

    var label: String {
        switch self {
        case .glass: "Glass"
        case .frosted: "Frosted Glass"
        case .tinted: "Tinted Glass"
        case .flat: "Flat Cards"
        case .plain: "No Cards"
        case .grouped: "Grouped List"
        }
    }
}

/// Written out, because the macro for it needs Xcode.
private struct InterfaceStyleKey: EnvironmentKey {
    static let defaultValue = InterfaceStyle.glass
}

extension EnvironmentValues {
    var interfaceStyle: InterfaceStyle {
        get { self[InterfaceStyleKey.self] }
        set { self[InterfaceStyleKey.self] = newValue }
    }
}

extension View {
    /// What a card or a button stands on.
    func surface(_ shape: some InsettableShape, tint: Color? = nil, isInteractive: Bool = false, isCard: Bool = false) -> some View {
        modifier(Surface(shape: shape, tint: tint, isInteractive: isInteractive, isCard: isCard))
    }

    /// Hides the glass of the window in the style that has none.
    func panelBackground() -> some View { modifier(PanelBackground()) }
}

private struct Surface<S: InsettableShape>: ViewModifier {
    let shape: S
    let tint: Color?
    let isInteractive: Bool
    let isCard: Bool
    @Environment(\.interfaceStyle) private var style
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        let isDark = colorScheme == .dark
        switch style {
        case .glass:
            content.glassEffect(.regular.tint(tint).interactive(isInteractive), in: shape)
        case .tinted:
            // Glass takes only one tint, so the color of the card goes on top of it.
            content
                .background(tint ?? .clear, in: shape)
                .glassEffect(.regular.tint(isDark ? .white.opacity(0.14) : .black.opacity(0.07)).interactive(isInteractive), in: shape)
        case .frosted:
            content.background {
                // The window already blurs what is behind it, so a see-through color looks frosted.
                shape.fill(Color(white: isDark ? 0.08 : 1).opacity(0.75))
                shape.fill(tint ?? .clear)
                shape.strokeBorder(isDark ? .white.opacity(0.12) : .black.opacity(0.1), lineWidth: 0.5)
            }
        case .flat:
            // What Apple recommends for things that stand on glass.
            content.background(tint.map(AnyShapeStyle.init) ?? AnyShapeStyle(.quinary), in: shape)
        case .plain:
            content.background {
                if let tint { shape.fill(tint) } else if !isCard { shape.fill(.quaternary) }
            }
        case .grouped:
            content.background {
                shape.fill(Color(white: isDark ? 0.19 : 1))
                shape.fill(tint ?? .clear)
            }
        }
    }
}

private struct PanelBackground: ViewModifier {
    @Environment(\.interfaceStyle) private var style
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.background {
            if style == .grouped { Color(white: colorScheme == .dark ? 0.12 : 0.95).ignoresSafeArea() }
        }
    }
}
