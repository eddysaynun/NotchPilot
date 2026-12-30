import AppKit
import PilotCore
@testable import NotchPilot

func check(_ ok: Bool, _ message: String) {
    if !ok { print("FAIL", message); exit(1) }
    print("PASS", message)
}

func checkThemes() throws {
    let original = Theme()
    func surface(_ theme: Theme, reduce: Bool = false, increased: Bool = false) -> ControlSurface {
        ControlSurface.resolve(theme: theme, reduceTransparency: reduce, increasedContrast: increased)
    }
    #if compiler(>=6.2)
    if #available(macOS 26, *) { check(surface(original) == .glass, "native NotchPilot glass") }
    else { check(surface(original) == .material, "standard material on earlier macOS") }
    #else
    check(surface(original) == .material, "standard material on earlier SDKs")
    #endif
    var theme = original
    theme.contrast = true
    check(surface(theme) == .solid && surface(original, reduce: true) == .solid &&
          surface(original, increased: true) == .solid, "opaque accessibility fallbacks")

    func readable(_ p: Palette) -> Bool {
        [p.background, p.groupColor].allSatisfy { bg in
            [p.foreground, p.highlight, p.warning.packed, p.error.packed, p.secondary.packed].allSatisfy {
                Palette.ratio($0, bg) >= 4.5
            }
        }
    }
    theme = original
    for preset in Preset.allCases {
        theme.select(preset)
        check(readable(theme.interface(true)) && readable(theme.interface(false)) &&
              readable(theme.panel()) && (preset == .notchPilot || surface(theme) == .solid),
              "\(preset.rawValue) contrast on both backgrounds and appearances")
    }
    let grayscale = stride(from: 0, through: 255, by: 3).map { $0 * 0x010101 }
    check(grayscale.allSatisfy { gray in
        var custom = original
        custom.dark = Palette(gray, gray, gray)
        let panel = custom.panel()
        return readable(custom.interface(true)) && readable(panel) &&
            Palette.ratio(panel.highlight, 0) >= 4.5 && Palette.ratio(panel.foreground, 0) >= 4.5
    }, "grayscale boundary cases and nonactivating panel buttons")
    let strong = original.interface(true, increasedContrast: true)
    check(strong.highContrast && Palette.ratio(strong.highlight, strong.groupColor) >= 7,
          "system high contrast preserves a strong accent")
    theme = original
    theme.light = Palette(0xffffff, 0xffeeee, 0xffff00)
    theme.dark = Palette(0x888888, 0x808080, 0x777777)
    let saved = theme
    check(readable(theme.interface(false)) && readable(theme.interface(true)) &&
          readable(theme.panel()) && theme == saved, "protect contrast without overwriting custom colors")
    theme.select(.smoke)
    check(theme.hasCustomColors && theme.light == nil && theme.dark == nil, "per-theme colors")
    theme = try JSONDecoder().decode(Theme.self, from: JSONEncoder().encode(theme))
    theme.select(.notchPilot)
    check(theme == saved, "restore both custom palettes across a relaunch")
    let legacy = Data(#"{"mode":"深色","preset":"NotchPilot","type":"系统默认","contrast":false}"#.utf8)
    let decoded = try JSONDecoder().decode(Theme.self, from: legacy)
    check(decoded.mode == .dark && decoded.preset == .notchPilot, "retain previous appearance choice")

    var prefs = Preferences()
    prefs.theme = saved
    prefs.theme.select(.nord)
    prefs.sound = true
    prefs.chime = PilotTone.bell.id
    prefs.tones = .distinct
    var reloaded = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(prefs))
    reloaded.theme.select(.notchPilot)
    check(reloaded.theme == saved && reloaded.sound && reloaded.chime == prefs.chime && reloaded.tones == prefs.tones,
          "appearance round trip retains event sounds and custom colors")
}

func checkSounds() throws {
    let sounds = SoundLibrary.system + PilotTone.allCases.map(\.id)
    check(sounds.count == 30 && Set(sounds).count == sounds.count, "unique sound picker options")
    for tone in PilotTone.allCases {
        let seconds = SoundLibrary.load(tone.id)?.duration ?? 0
        check(seconds > 0.1 && seconds < 1.5, "decode bundled \(tone.rawValue) clip")
    }
    let encoder = JSONEncoder()
    let decoder = JSONDecoder()
    var prefs = Preferences()
    check(prefs.tones == .pixel && prefs.chime == PilotTone.pixelDone.id && !prefs.sound,
          "new installs use Pixel for all events without enabling audio")
    let fresh = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
    check(fresh.tones == .pixel, "Pixel survives a relaunch")

    prefs.sound = true
    prefs.chime = PilotTone.rise.id
    prefs.volume = 0.23
    var legacy = try JSONSerialization.jsonObject(with: encoder.encode(prefs)) as! [String: Any]
    legacy.removeValue(forKey: "eventSounds")
    let saved = try decoder.decode(Preferences.self, from: JSONSerialization.data(withJSONObject: legacy))
    check(saved.sound && saved.volume == prefs.volume && saved.chime == prefs.chime &&
          AlertEvent.allCases.allSatisfy { saved.tones.tone(for: $0, default: saved.chime) == prefs.chime },
          "upgrades without event overrides keep using the user's chosen sound")
    for tones in [EventSounds.glow, .distinct, EventSounds()] {
        prefs.tones = tones
        let reloaded = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
        check(reloaded == prefs, "saved event choices survive a relaunch")
    }
    prefs.tones = .glow
    prefs.tones[.waiting] = PilotTone.pixelWaiting.id
    prefs.tones[.approval] = EventSounds.silent
    let mixed = try decoder.decode(Preferences.self, from: encoder.encode(prefs))
    check(mixed.tones == prefs.tones && mixed.tones[.done] == PilotTone.glowDone.id &&
          EventSounds.glow[.waiting] == PilotTone.glowWaiting.id, "mix and mute clips without altering presets")
}

func checkActivity() {
    let chart = ActivityScale(window: 100...147, counts: [99: 9, 101: 1, 122: 2, 147: 1, 148: 9])
    check(chart.slot(at: -4, width: 240) == 100 && chart.slot(at: 240, width: 240) == 147 &&
          chart.slot(at: 500, width: 240) == 147 && chart.slot(at: 5, width: 0) == 100,
          "clamp drags at both edges and during resize")
    check((0..<48).allSatisfy { chart.slot(at: CGFloat($0 * 5 + 2), width: 240) == $0 + 100 },
          "all 48 periods are directly selectable")
    check(chart.adjacent(to: nil, forward: false) == 147 && chart.adjacent(to: nil, forward: true) == 101 &&
          chart.adjacent(to: 101, forward: true) == 122 && chart.adjacent(to: 101, forward: false) == nil &&
          chart.adjacent(to: 147, forward: true) == nil, "keyboard navigation skips empty slots and returns to all")
    check(chart.available(including: 120) == [101,120,122,147], "filtered time remains removable")
}

@MainActor
func checkPanelPlacement() {
    _ = NSApplication.shared
    let model = Model(prefs: Preferences(), preview: true)
    model.bar = 32
    let panel = Panel(model: model)
    defer { panel.close() }
    let laptop = NSRect(x: 0, y: 0, width: 1512, height: 982)
    let compact = NSRect(x: 624, y: 950, width: 265, height: 32)
    panel.place(size: model.size, in: laptop, animate: false)
    check(!panel.isMovable && panel.frame == compact, "anchor the notch to the full screen above the work area")

    panel.setFrameOrigin(NSPoint(x: compact.minX, y: compact.minY - 69))
    check(panel.frame != panel.targetFrame, "simulate a displaced panel with an unchanged target")
    panel.place(size: model.size, in: laptop, animate: false)
    check(panel.frame == compact && panel.targetFrame == compact, "restore the notch and hover target on wake")

    panel.setFrameOrigin(NSPoint(x: compact.minX + 120, y: compact.minY - 69))
    RunLoop.main.run(until: Date().addingTimeInterval(0.05))
    check(panel.frame == compact, "recover from a late system move without another display notification")

    model.expanded = true
    panel.place(size: model.size, in: laptop, animate: true)
    let external = NSRect(x: -320, y: laptop.maxY, width: 1920, height: 1080)
    model.gap = 0
    model.bar = 22
    panel.place(size: model.size, in: external, animate: false)
    let restored = panel.frame
    check(restored.midX == external.midX && restored.maxY == external.maxY && restored.size == model.size,
          "move the open panel to a display above the laptop")
    RunLoop.main.run(until: Date().addingTimeInterval(0.3))
    check(panel.frame == restored, "a previous resize cannot pull the panel back to a disconnected display")
}

try checkThemes()
try checkSounds()
checkActivity()
try MainActor.assumeIsolated {
    let (model, request) = try previewFixture()
    model.requests = [request]
    model.sessions[1].phase = .waiting
    check(model.attention == 2, "navigation badge includes approvals and waiting sessions")
    model.expanded = true
    let regular = model.size
    model.prefs.privacy = true
    check(model.size.height < regular.height && model.size.width == regular.width, "compact private rows")
    model.filter = .starred
    check(model.visible.count == 1 && model.size.height == model.bar + PanelMetrics.filters +
          PanelMetrics.rowHeight(privateMode: true) + PanelMetrics.bottom, "single-row notch height")
    model.prefs.stars = SessionMarks()
    check(model.visible.isEmpty && model.size.height > model.bar + PanelMetrics.filters, "empty notch state")
    model.filter = .all
    model.page = .approvals
    let approval = model.size
    model.prefs.privacy = false
    model.gap = 246
    check(model.size.height == approval.height && model.size.width >= model.gap + 388,
          "fixed approval actions and camera clearance")
    model.expanded = false
    model.toast = model.sessions[1]
    let toast = model.size
    model.prefs.privacy = true
    check(model.size.height < toast.height && model.size.width == toast.width, "private notification dimensions")
}

if CommandLine.arguments.count == 3, CommandLine.arguments[1] == "--render" {
    let output = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
    try MainActor.assumeIsolated { try renderPreviews(in: output) }
}

MainActor.assumeIsolated { checkPanelPlacement() }
