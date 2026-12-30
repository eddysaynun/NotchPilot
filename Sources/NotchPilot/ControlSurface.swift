import SwiftUI

// Only the floating control layer gets glass. Let the system adapt it to
// what scrolls underneath. Keep content and accessibility fallbacks opaque.
enum ControlSurface {
    case glass, material, solid

    static func resolve(theme: Theme, reduceTransparency: Bool, increasedContrast: Bool) -> Self {
        guard theme.preset == .notchPilot, !theme.contrast,
              !reduceTransparency, !increasedContrast else { return .solid }
        #if compiler(>=6.2)
        if #available(macOS 26, *) { return .glass }
        #endif
        return .material
    }
}

private struct ControlSurfaceModifier: ViewModifier {
    let theme: Theme
    @Environment(\.palette) private var palette
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let style = ControlSurface.resolve(theme: theme, reduceTransparency: reduceTransparency,
                                           increasedContrast: contrast == .increased)
        if style == .solid {
            let strong = theme.contrast || contrast == .increased
            content.foregroundStyle(palette.fg).background(palette.group, in: Capsule())
                .overlay(Capsule().strokeBorder(strong ? palette.secondary : palette.separator))
        } else {
            #if compiler(>=6.2)
            if #available(macOS 26, *), style == .glass {
                content.foregroundStyle(.primary).glassEffect(.regular, in: Capsule())
            } else {
                content.foregroundStyle(.primary).background(.regularMaterial, in: Capsule())
            }
            #else
            content.foregroundStyle(.primary).background(.regularMaterial, in: Capsule())
            #endif
        }
    }
}

extension View {
    func controlSurface(_ theme: Theme) -> some View {
        modifier(ControlSurfaceModifier(theme: theme))
    }

    // Nonactivating panels lose system glass tints when another app is key.
    // Keep primary decisions legible and stable across activation changes.
    func panelAction(tint: Color) -> some View {
        foregroundStyle(.black).padding(.horizontal, 15).frame(height: 32)
            .background(tint, in: Capsule()).contentShape(Capsule())
    }
}
