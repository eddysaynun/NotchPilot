import SwiftUI
import PilotCore

extension AlertEvent {
    var label: (icon: String, title: String) {
        switch self {
        case .done: return ("checkmark.circle", "任务完成")
        case .waiting: return ("bubble.left", "等待回复")
        case .failed: return ("exclamationmark.triangle", "任务出错")
        case .stopped: return ("stop.circle", "任务中断")
        case .approval: return ("checkmark.shield", "待审批")
        }
    }
}

private extension PilotTone {
    var title: String {
        switch self {
        case .pixelDone: return "像素 · 完成"
        case .glowDone: return "柔光 · 完成"
        case .pixelWaiting: return "像素 · 等待回复"
        case .glowWaiting: return "柔光 · 等待回复"
        case .pixelFailed: return "像素 · 出错"
        case .glowFailed: return "柔光 · 出错"
        case .pixelStopped: return "像素 · 中断"
        case .glowStopped: return "柔光 · 中断"
        case .pixelApproval: return "像素 · 审批"
        case .glowApproval: return "柔光 · 审批"
        case .wood: return "木音"
        case .drop: return "水滴"
        case .rise: return "轻跃"
        case .porcelain: return "清瓷"
        case .pulse: return "低鸣"
        case .bell: return "风铃"
        }
    }
}

struct SoundSettings: View {
    @ObservedObject var model: Model
    @State private var files = [String]()
    @State private var previousTones: EventSounds?
    @State private var error: String?

    var body: some View {
        GroupBoxView {
            Row("speaker.wave.2", "提醒音") { Switch(label: "提醒音", value: $model.prefs.sound) }
            Divider()
            Row("speaker", "音量") {
                Slider(value: $model.prefs.volume, in: 0...1).frame(width: 153).accessibilityLabel("音量")
                Text("\(Int((100 * model.prefs.volume).rounded()))%").monospacedDigit().frame(width: 42, alignment: .trailing)
            }
            if AlertEvent.allCases.contains(where: { model.prefs.tones[$0] == EventSounds.inherited }) {
                Divider()
                Row("waveform", "默认音效") {
                    SoundPicker(model: model, title: "默认音效", files: files, selection: $model.prefs.chime)
                }
            }
        }
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("事件音效").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if let previousTones {
                    Button("撤销") {
                        model.player.stopPreview()
                        model.prefs.tones = previousTones
                        self.previousTones = nil
                    }.help("撤销上一次批量更改")
                }
                Menu("批量设置") {
                    preset("像素", .pixel)
                    preset("柔光", .glow)
                    preset("经典", .distinct)
                    Divider()
                    preset("全部跟随默认", EventSounds())
                }.fixedSize()
            }.padding(.horizontal, 2)
            GroupBoxView {
                ForEach(AlertEvent.allCases, id: \.self) { event in
                    if event != AlertEvent.allCases.first { Divider() }
                    Row(event.label.icon, event.label.title) {
                        SoundPicker(model: model, title: event.label.title, files: files, allowsDefault: true,
                                    selection: Binding(get: { model.prefs.tones[event] }, set: {
                                        previousTones = nil
                                        model.prefs.tones[event] = $0
                                    }))
                    }
                }
            }
        }
        Button(action: openFolder) {
            Label("打开声音文件夹…", systemImage: "folder")
        }.help("将 10 秒以内、最大 8 MB 的短音频放入 ~/Library/Sounds")
            .onAppear(perform: refresh)
            .onDisappear { model.player.stopPreview() }
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in refresh() }
            .alert("音效不可用", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("好") {}
            } message: { Text(error ?? "") }
    }

    private func preset(_ title: String, _ tones: EventSounds) -> some View {
        Button {
            guard model.prefs.tones != tones else { return }
            model.player.stopPreview()
            previousTones = model.prefs.tones
            model.prefs.tones = tones
        } label: {
            if model.prefs.tones == tones { Label(title, systemImage: "checkmark") }
            else { Text(title) }
        }
    }

    private func refresh() {
        guard !model.preview else { return }
        files = SoundLibrary.files()
    }

    private func openFolder() {
        do {
            try FileManager.default.createDirectory(at: SoundLibrary.personal, withIntermediateDirectories: true)
            if !NSWorkspace.shared.open(SoundLibrary.personal) { error = "无法打开 ~/Library/Sounds。" }
        } catch { self.error = error.localizedDescription }
    }
}

private struct SoundChoice: Identifiable {
    let id: String
    let title: String

    static let builtIn = PilotTone.allCases.map { SoundChoice(id: $0.id, title: $0.title) }
    static let system = SoundLibrary.system.map { SoundChoice(id: $0, title: $0) }
    static let overrides = [SoundChoice(id: EventSounds.inherited, title: "跟随默认"),
                            SoundChoice(id: EventSounds.silent, title: "静音")]

    static func personal(_ file: String) -> Self {
        SoundChoice(id: SoundLibrary.personalPrefix + file, title: file)
    }

    static func label(_ id: String, files: [String]) -> String {
        if let choice = (overrides + builtIn + system).first(where: { $0.id == id }) { return choice.title }
        if let file = files.first(where: { personal($0).id == id }) { return file }
        return "缺失 · 暂用 Pop"
    }
}

private struct SoundPicker: View {
    @ObservedObject var model: Model
    let title: String
    let files: [String]
    var allowsDefault = false
    @Binding var selection: String
    @Environment(\.palette) private var palette
    @State private var choosing = false
    @State private var failed = false

    var body: some View {
        let label = SoundChoice.label(selection, files: files)
        HStack(spacing: 8) {
            Button { choosing.toggle() } label: {
                HStack {
                    Text(verbatim: label).lineLimit(1).truncationMode(.middle)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .medium))
                }.padding(.horizontal, 10).frame(width: 154, height: 28)
                    .background(palette.fg.opacity(0.07), in: RoundedRectangle(cornerRadius: 7))
                    .contentShape(Rectangle())
            }.buttonStyle(HighlightButtonStyle()).accessibilityLabel(title).accessibilityValue(label)
                .help(label)
                .popover(isPresented: $choosing, arrowEdge: .leading) {
                    SoundChooser(model: model, files: files, allowsDefault: allowsDefault, selection: $selection)
                }
            AuditionButton(player: model.player, name: selection == EventSounds.inherited ? model.prefs.chime : selection,
                           title: title, volume: model.prefs.volume) { failed = true }
                .alert("音效不可用", isPresented: $failed) {
                    Button("好") {}
                } message: { Text(SoundChooser.failure) }
        }
    }
}

struct SoundChooser: View {
    @ObservedObject var model: Model
    let files: [String]
    let allowsDefault: Bool
    @Binding var selection: String
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var failed = false
    @State private var hovered: String?
    static let failure = "请检查音频文件和输出设备。个人音效最长 10 秒，最大 8 MB。"

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if allowsDefault { grid(SoundChoice.overrides) }
                    section("NotchPilot", SoundChoice.builtIn)
                    if !files.isEmpty { section("我的音效", files.map(SoundChoice.personal)) }
                    section("系统音效", SoundChoice.system)
                }.padding(12)
            }.scrollBounceBehavior(.basedOnSize)
                .onAppear { proxy.scrollTo(selection, anchor: .center) }
        }
            .frame(width: 388, height: 480)
            .font(.system(.body, design: model.prefs.theme.type.design))
            .foregroundStyle(palette.fg).background(palette.bg)
            .onDisappear { model.player.stopPreview() }
            .alert("音效不可用", isPresented: $failed) { Button("好") {} } message: { Text(Self.failure) }
    }

    private func section(_ name: String, _ choices: [SoundChoice]) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(name).font(.callout.weight(.semibold)).foregroundStyle(palette.secondary)
                .padding(.leading, 7).accessibilityAddTraits(.isHeader)
            grid(choices)
        }
    }

    private func grid(_ choices: [SoundChoice]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 2) {
            ForEach(choices) { choice in
                let selected = choice.id == selection
                HStack(spacing: 2) {
                    Button {
                        if choice.id.hasPrefix(SoundLibrary.personalPrefix), SoundLibrary.load(choice.id) == nil {
                            failed = true
                            return
                        }
                        selection = choice.id
                        dismiss()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                .foregroundStyle(palette.accent).opacity(selected ? 1 : 0)
                            Text(verbatim: choice.title).fontWeight(selected ? .semibold : .regular)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: 0)
                        }.frame(height: 30).contentShape(Rectangle())
                    }.buttonStyle(.plain).accessibilityLabel(choice.title).accessibilityAddTraits(selected ? .isSelected : [])
                        .help(choice.title)
                    if choice.id != EventSounds.silent {
                        AuditionButton(player: model.player,
                                       name: choice.id == EventSounds.inherited ? model.prefs.chime : choice.id,
                                       title: choice.title, volume: model.prefs.volume) { failed = true }
                    }
                }.padding(.horizontal, 7)
                    .background(palette.accent.opacity(selected ? 0.13 : hovered == choice.id ? 0.07 : 0),
                                in: RoundedRectangle(cornerRadius: 7))
                    .onHover { hovered = $0 ? choice.id : nil }.id(choice.id)
            }
        }
    }
}

private struct AuditionButton: View {
    @ObservedObject var player: AlertPlayer
    let name: String
    let title: String
    let volume: Double
    let failure: () -> Void
    @State private var id = UUID()
    @Environment(\.palette) private var palette

    var body: some View {
        let silent = name == EventSounds.silent
        let playing = player.source == .preview(id)
        let label = silent ? "已静音" : volume == 0 ? "音量为零" : playing ? "停止试听" : "试听" + title
        Button {
            if playing { player.stop() }
            else if !player.play(name, volume: volume, source: .preview(id)) { failure() }
        } label: {
            Image(systemName: silent ? "speaker.slash" : playing ? "stop.circle.fill" : "play.circle")
                .font(.system(size: 16)).foregroundStyle(playing ? palette.accent : palette.fg)
                .frame(width: 28, height: 28).contentShape(Rectangle())
        }.buttonStyle(HighlightButtonStyle()).disabled(silent || volume == 0)
            .accessibilityLabel(label).help(label)
    }
}
