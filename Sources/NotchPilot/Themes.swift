import SwiftUI

enum Mode: String, Codable, CaseIterable {
    case system = "跟随系统", light = "浅色", dark = "深色"
    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

enum Typography: String, Codable, CaseIterable {
    case system = "系统默认", rounded = "圆体", mono = "等宽", serif = "衬线"
    var design: Font.Design {
        switch self {
        case .system: return .default
        case .rounded: return .rounded
        case .mono: return .monospaced
        case .serif: return .serif
        }
    }
}

extension Color {
    init(rgb: Int) {
        self.init(.sRGB, red: Double((rgb >> 16) & 255)/255, green: Double((rgb >> 8) & 255)/255,
                  blue: Double(rgb & 255)/255, opacity: 1)
    }
    var packed: Int {
        guard let c = NSColor(self).usingColorSpace(.sRGB) else { return 0 }
        func channel(_ v: CGFloat) -> Int { Int(min(255, max(0, (v * 255).rounded()))) }
        return channel(c.redComponent) << 16 | channel(c.greenComponent) << 8 | channel(c.blueComponent)
    }
}

struct Palette: Codable, Equatable {
    var background: Int
    var foreground: Int
    var highlight: Int
    init(_ bg: Int, _ fg: Int, _ accent: Int) {
        background = bg
        foreground = fg
        highlight = accent
    }
    var bg: Color { Color(rgb: background) }
    var fg: Color { Color(rgb: foreground) }
    var accent: Color { Color(rgb: highlight) }
}

// Backgrounds and text colors are stored as sRGB. Resolve contrast for display only,
// so choosing a new theme or toggling accessibility never rewrites custom colors.
extension Palette {
    static func luminance(_ rgb: Int) -> Double {
        func channel(_ shift: Int) -> Double {
            let v = Double((rgb >> shift) & 255) / 255
            return v <= 0.04045 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * channel(16) + 0.7152 * channel(8) + 0.0722 * channel(0)
    }

    static func ratio(_ first: Int, _ second: Int) -> Double {
        let a = luminance(first), b = luminance(second)
        return (max(a, b) + 0.05) / (min(a, b) + 0.05)
    }

    static func blend(_ rgb: Int, toward target: Int, amount: Double) -> Int {
        var result = 0
        for shift in [0, 8, 16] {
            let a = Double((rgb >> shift) & 255), b = Double((target >> shift) & 255)
            result |= Int((a + (b - a) * amount).rounded()) << shift
        }
        return result
    }

    var dark: Bool { Self.luminance(background) < 0.179 }
    var groupColor: Int {
        if background == 0x141619 { return 0x202328 }
        if background == 0xf6f7f9 { return 0xffffff }
        let color = Self.blend(background, toward: 0xffffff, amount: dark ? 0.055 : 0.50)
        // A midtone background may leave no contrast budget for raised surfaces.
        return dark && Self.luminance(color) > 0.16 ? background : color
    }
    var group: Color { Color(rgb: groupColor) }

    func legible(_ rgb: Int, minimum: Double = 4.5) -> Int {
        let surface = groupColor
        func meetsGoal(_ candidate: Int) -> Bool {
            Self.ratio(candidate, surface) >= minimum && Self.ratio(candidate, background) >= minimum
        }
        if meetsGoal(rgb) { return rgb }
        let endpoint = dark ? 0xffffff : 0
        for step in 1...20 {
            let candidate = Self.blend(rgb, toward: endpoint, amount: Double(step) / 20)
            if meetsGoal(candidate) { return candidate }
        }
        return endpoint
    }

    var secondary: Color { Color(rgb: legible(dark ? 0xaeb9c9 : 0x535f70)) }
    var warning: Color { Color(rgb: legible(dark ? 0xffc170 : 0x914500)) }
    var error: Color { Color(rgb: legible(dark ? 0xff8e92 : 0xbb2c38)) }
    var separator: Color { fg.opacity(0.13) }
    var highContrast: Bool {
        (background == 0 && foreground == 0xffffff) || (background == 0xffffff && foreground == 0)
    }
}

enum Preset: String, CaseIterable, Codable {
    case notchPilot = "NotchPilot", smoke = "Smoke"
    case mono = "Monochrome", cat = "Catppuccin", forest = "Everforest", github = "GitHub"
    case gruv = "Gruvbox", nord = "Nord", solar = "Solarized"
    func palette(_ dark: Bool) -> Palette {
        switch self {
        case .notchPilot: return dark ? Palette(0x141619, 0xf3f6fa, 0x8fc5ff) : Palette(0xf6f7f9, 0x19202a, 0x145bb8)
        case .smoke: return dark ? Palette(0x353d47, 0xf8faff, 0xdaeaff) : Palette(0xc5cdd6, 0x19232f, 0x304e70)
        case .mono: return dark ? Palette(0x151515, 0xf6f6f6, 0xffffff) : Palette(0xfafafa, 0x171717, 0x101010)
        case .cat: return dark ? Palette(0x1e1e2e, 0xcdd6f4, 0xcba6f7) : Palette(0xeff1f5, 0x4c4f69, 0x8839ef)
        case .forest: return dark ? Palette(0x2d353b, 0xd3c6aa, 0xa7c080) : Palette(0xfdf6e3, 0x5c6a72, 0x8da101)
        case .github: return dark ? Palette(0x0d1117, 0xf0f6fc, 0x4493f8) : Palette(0xffffff, 0x1f2328, 0x0969da)
        case .gruv: return dark ? Palette(0x282828, 0xebdbb2, 0x8ec07c) : Palette(0xfbf1c7, 0x3c3836, 0x076678)
        case .nord: return dark ? Palette(0x2e3440, 0xeceff4, 0x88c0d0) : Palette(0xeceff4, 0x2e3440, 0x5e81ac)
        case .solar: return dark ? Palette(0x002b36, 0x93a1a1, 0x2aa198) : Palette(0xfdf6e3, 0x586e75, 0x268bd2)
        }
    }
}

struct Theme: Codable, Equatable {
    var mode = Mode.system
    var preset = Preset.notchPilot
    var type = Typography.system
    var contrast = false
    var light: Palette?
    var dark: Palette?

    // Keep existing light/dark fields readable by older builds. Only save other
    // presets when the user has actually customized one of their colors.
    private struct Overrides: Codable, Equatable {
        let light: Palette?
        let dark: Palette?
    }
    private var saved: [String: Overrides]?
    var hasCustomColors: Bool { light != nil || dark != nil || saved?.isEmpty == false }

    func colors(for candidate: Preset, dark isDark: Bool) -> Palette {
        if candidate == preset { return (isDark ? dark : light) ?? candidate.palette(isDark) }
        let colors = saved?[candidate.rawValue]
        return (isDark ? colors?.dark : colors?.light) ?? candidate.palette(isDark)
    }

    mutating func select(_ choice: Preset) {
        guard choice != preset else { return }
        var all = saved ?? [:]
        if light != nil || dark != nil {
            all[preset.rawValue] = Overrides(light: light, dark: dark)
        }
        let next = all.removeValue(forKey: choice.rawValue)
        preset = choice
        light = next?.light
        dark = next?.dark
        saved = all.isEmpty ? nil : all
    }

    func interface(_ isDark: Bool, increasedContrast: Bool = false) -> Palette {
        var p = colors(for: preset, dark: isDark)
        let strong = contrast || increasedContrast
        if strong {
            p.background = isDark ? 0 : 0xffffff
            p.foreground = isDark ? 0xffffff : 0
        }
        p.foreground = p.legible(p.foreground)
        p.highlight = p.legible(p.highlight, minimum: strong ? 7 : 4.5)
        return p
    }

    // Keep the crown legible over the black camera housing even when a custom
    // dark palette has a light background. Never overwrite the saved colors.
    func panel(increasedContrast: Bool = false) -> Palette {
        var p = interface(true, increasedContrast: increasedContrast)
        if Palette.luminance(p.background) > 0.085 {
            p.background = 0x141619
            p.foreground = p.legible(p.foreground)
            p.highlight = p.legible(p.highlight)
        }
        return p
    }
    var signal: Color { panel().accent }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Theme().interface(true)
}
extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

struct ThemeSettings: View {
    @Binding var theme: Theme
    @Environment(\.palette) private var palette
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @ScaledMetric(relativeTo: .callout) private var swatchWidth: CGFloat = 160
    @State private var editingDark: Bool?
    @State private var resetRequested = false

    private var dark: Bool { editingDark ?? (scheme == .dark) }
    private var original: Palette { theme.colors(for: theme.preset, dark: dark) }
    private var strong: Bool { theme.contrast || contrast == .increased }

    var body: some View {
        GroupBoxView("主题") {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: swatchWidth), spacing: 6)], spacing: 5) {
                ForEach(Preset.allCases, id: \.self) { preset in
                    swatch(preset)
                }
            }.padding(.vertical, 10)
            Divider()
            Row("textformat.size", "字体") {
                Picker("字体", selection: $theme.type) {
                    ForEach(Typography.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 136)
            }
            Divider()
            Row("circle.lefthalf.filled", "高对比度") {
                Switch(label: "高对比度", value: $theme.contrast)
            }
            // Keep an explicit choice from older installations until the user opts into system appearance.
            if theme.mode != .system {
                Divider()
                Row("display", "窗口外观") {
                    Text(theme.mode.rawValue).foregroundStyle(palette.secondary)
                    Button("跟随系统") { theme.mode = .system }
                }
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("自定义配色").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                Picker("编辑配色", selection: Binding(get: { dark }, set: { editingDark = $0 })) {
                    Text("浅色").tag(false)
                    Text("深色").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 128)
            }.padding(.horizontal, 2)
            GroupBoxView {
                colorRow("强调色", \.highlight)
                Divider()
                colorRow("背景", \.background).disabled(strong)
                Divider()
                colorRow("前景", \.foreground).disabled(strong)
            }
        }
        HStack {
            if !strong && theme.interface(dark) != original {
                Label("已提高文字对比度，保留原色值", systemImage: "circle.lefthalf.filled")
                    .foregroundStyle(palette.secondary).font(.callout)
            }
            Spacer()
            Button("恢复默认外观") {
                if theme.hasCustomColors { resetRequested = true }
                else { theme = Theme(); editingDark = nil }
            }.disabled(theme == Theme())
            .confirmationDialog("恢复默认外观并清除所有自定义配色？", isPresented: $resetRequested, titleVisibility: .visible) {
                Button("恢复默认外观", role: .destructive) { theme = Theme(); editingDark = nil }
                Button("取消", role: .cancel) {}
            }
        }
    }

    private func swatch(_ preset: Preset) -> some View {
        let selected = theme.preset == preset
        let sample = theme.colors(for: preset, dark: scheme == .dark)
        return Button {
            theme.select(preset)
        } label: {
            HStack(spacing: 8) {
                Wave(live: false, tint: Color(rgb: sample.legible(sample.highlight)))
                    .frame(width: 36, height: 28)
                    .background(sample.bg, in: RoundedRectangle(cornerRadius: 7))
                    .overlay(RoundedRectangle(cornerRadius: 7).strokeBorder(palette.separator))
                    .accessibilityHidden(true)
                Text(preset.rawValue).lineLimit(1).font(.callout.weight(selected ? .semibold : .regular))
                Spacer(minLength: 0)
                if selected { Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(palette.accent) }
            }.padding(.horizontal, 8).frame(minHeight: 42).contentShape(Rectangle())
        }
        .buttonStyle(HighlightButtonStyle(selected: selected))
        .accessibilityLabel(preset.rawValue).accessibilityAddTraits(selected ? .isSelected : [])
        .help(preset == .notchPilot ? "NotchPilot · Liquid Glass" : preset.rawValue)
    }

    private func colorRow(_ label: String, _ key: WritableKeyPath<Palette, Int>) -> some View {
        let value = Binding<Color>(get: { Color(rgb: original[keyPath: key]) }, set: { color in
            var new = original
            new[keyPath: key] = color.packed
            if dark { theme.dark = new } else { theme.light = new }
        })
        return HStack {
            Text(label)
            Spacer()
            Text(String(format: "#%06X", original[keyPath: key]))
                .font(.system(.callout, design: .monospaced)).foregroundStyle(palette.secondary)
            ColorPicker(label, selection: value, supportsOpacity: false).labelsHidden()
        }.frame(minHeight: 42)
    }
}
