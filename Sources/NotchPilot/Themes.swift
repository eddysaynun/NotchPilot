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

enum Preset: String, CaseIterable, Codable {
    case notchPilot = "NotchPilot", smoke = "Smoke"
    case mono = "Monochrome", cat = "Catppuccin", forest = "Everforest", github = "GitHub"
    case gruv = "Gruvbox", nord = "Nord", solar = "Solarized"
    func palette(_ dark: Bool) -> Palette {
        switch self {
        case .notchPilot: return dark ? Palette(0x101317, 0xf8faff, 0xbdd9ff) : Palette(0xdde1e7, 0x1a2029, 0x335880)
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
    func effective(_ isDark: Bool) -> Palette {
        var value = (isDark ? dark : light) ?? preset.palette(isDark)
        if contrast {
            value.foreground = isDark ? 0xffffff : 0
            value.background = isDark ? 0 : 0xffffff
        }
        return value
    }
    var secondaryOpacity: Double { contrast ? 0.93 : 0.64 }
    func frost(_ dark: Bool) -> Frost? {
        guard !contrast else { return nil }
        switch preset {
        case .notchPilot: return Frost(dark: dark, opacity: dark ? 0.065 : 0.56)
        case .smoke: return Frost(dark: dark, opacity: dark ? 0.135 : 0.39)
        default: return nil
        }
    }
    var signal: Color {
        let c = effective(true).accent
        let rgb = NSColor(c).usingColorSpace(.sRGB)
        guard let rgb else { return .white }
        let brightness = 0.299 * rgb.redComponent + 0.587 * rgb.greenComponent + 0.114 * rgb.blueComponent
        return brightness < 0.42 ? .white : c
    }
}

struct Frost {
    let dark: Bool
    let opacity: Double

    func card(radius: CGFloat) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fill = LinearGradient(colors: [.white.opacity(opacity + 0.054), .white.opacity(opacity)],
                                  startPoint: .topLeading, endPoint: .bottomTrailing)
        let rim = LinearGradient(colors: [.white.opacity(dark ? 0.23 : 0.88), .white.opacity(dark ? 0.06 : 0.24)],
                                 startPoint: .topLeading, endPoint: .bottomTrailing)
        return shape.fill(fill)
            .overlay(shape.strokeBorder(rim, lineWidth: 0.85))
            .shadow(color: .black.opacity(dark ? 0.10 : 0.045), radius: 8, y: 4)
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Theme().effective(true)
}
private struct FrostKey: EnvironmentKey {
    static let defaultValue: Frost? = nil
}
extension EnvironmentValues {
    var frost: Frost? {
        get { self[FrostKey.self] }
        set { self[FrostKey.self] = newValue }
    }
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

struct ThemeSettings: View {
    @Binding var theme: Theme
    @Environment(\.colorScheme) private var scheme
    @State private var choosing = false
    private var dark: Bool { scheme == .dark }
    private var palette: Palette { theme.effective(dark) }
    private func sample(_ scheme: Bool) -> some View {
        let p = theme.effective(scheme)
        return VStack(alignment: .leading, spacing: 5) {
            Capsule().fill(p.accent).frame(width: 23, height: 4)
            Capsule().fill(p.fg.opacity(0.28)).frame(width: 41, height: 3)
            Capsule().fill(p.fg.opacity(0.28)).frame(width: 31, height: 3)
        }.frame(width: 65, height: 43).background(p.bg)
    }
    private func chip(_ preset: Preset) -> some View {
        let p = preset.palette(dark)
        return Text("Aa").font(.system(size: 12,weight: .semibold)).foregroundStyle(p.accent)
            .frame(width: 28,height: 28).background(p.bg, in: Circle())
            .overlay(Circle().strokeBorder(p.fg.opacity(0.14)))
    }
    private func colorRow(_ label: String, _ key: WritableKeyPath<Palette,Int>) -> some View {
        let value = Binding<Color>(get: { Color(rgb: palette[keyPath:key]) }, set: { color in
            var p = (dark ? theme.dark : theme.light) ?? theme.preset.palette(dark)
            p[keyPath:key] = color.packed
            if dark { theme.dark = p } else { theme.light = p }
        })
        return HStack {
            Text(label)
            Spacer()
            Text(String(format: "#%06X", palette[keyPath:key])).font(.system(size: 11, design: .monospaced)).opacity(0.68)
            ColorPicker(label, selection: value, supportsOpacity: false).labelsHidden()
        }.frame(height: 39)
    }
    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("颜色模式")
                Spacer()
                ForEach(Mode.allCases, id: \.self) { mode in
                    Button { theme.mode = mode } label: {
                        VStack(spacing: 5) {
                            ZStack {
                                sample(mode == .dark)
                                if mode == .system {
                                    sample(true).mask(alignment: .trailing) { Rectangle().frame(width: 33) }
                                }
                            }.clipShape(RoundedRectangle(cornerRadius: 8)).overlay {
                                RoundedRectangle(cornerRadius: 8).strokeBorder(theme.mode == mode ? palette.accent : palette.fg.opacity(0.14), lineWidth: theme.mode == mode ? 2 : 1)
                            }
                            Text(mode.rawValue).font(.caption)
                        }
                    }.buttonStyle(.plain)
                }
            }.padding(.vertical, 12)
            Divider()
            HStack {
                Text("高对比度")
                Spacer()
                Toggle("高对比度", isOn: $theme.contrast).labelsHidden().controlSize(.regular)
            }.frame(height: 44)
            Divider()
            HStack {
                Text("主题")
                Spacer()
                Button {
                    choosing.toggle()
                } label: {
                    HStack(spacing: 8) {
                        chip(theme.preset)
                        Text(theme.preset.rawValue)
                        Image(systemName: "chevron.up.chevron.down").font(.caption)
                    }.padding(.leading, 3).padding(.trailing, 10).frame(height: 34)
                        .background(.primary.opacity(0.055), in: Capsule())
                }.buttonStyle(.plain).popover(isPresented: $choosing, arrowEdge: .bottom) {
                    VStack(spacing: 2) {
                        ForEach(Preset.allCases, id: \.self) { p in
                            Button {
                                theme.preset = p
                                theme.light = nil
                                theme.dark = nil
                                choosing = false
                            } label: {
                                HStack {
                                    chip(p)
                                    Text(p.rawValue)
                                    Spacer()
                                    if theme.preset == p { Image(systemName: "checkmark") }
                                }.padding(.horizontal, 9).frame(width: 195, height: 37)
                                    .background(.primary.opacity(theme.preset == p ? 0.08 : 0), in: RoundedRectangle(cornerRadius: 8))
                                    .contentShape(Rectangle())
                            }.buttonStyle(.plain)
                        }
                    }.padding(8).foregroundStyle(Color.primary)
                }
            }.frame(height: 50)
            Divider()
            colorRow("强调色", \.highlight)
            Divider()
            colorRow("背景", \.background).disabled(theme.contrast)
            Divider()
            colorRow("前景", \.foreground).disabled(theme.contrast)
            Divider()
            HStack {
                Text("字体")
                Spacer()
                Picker("字体", selection: $theme.type) {
                    ForEach(Typography.allCases, id: \.self) { Text($0.rawValue).tag($0) }
                }.labelsHidden().frame(width: 130)
            }.frame(height: 44)
        }.padding(.horizontal, 16).background {
            if let frost = theme.frost(dark) {
                frost.card(radius: 15)
            } else {
                RoundedRectangle(cornerRadius: 15).fill(palette.fg.opacity(0.045))
            }
        }
        HStack { Spacer(); Button("恢复默认外观") { theme = Theme() } }
    }
}
